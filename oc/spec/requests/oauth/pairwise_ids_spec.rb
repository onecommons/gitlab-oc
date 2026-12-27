# frozen_string_literal: true

require 'spec_helper'

# Signs one user in to two providers and looks at everything each of them gets.
RSpec.describe 'OAuth applications with private user IDs', feature_category: :system_access do
  let_it_be(:owner) { create(:user) }
  let_it_be(:group) { create(:group, name: 'visible-group') }
  let_it_be_with_reload(:user) do
    create(:user, name: 'Visible Person', username: 'visible-username', public_email: '',
      current_sign_in_at: 3.minutes.ago, developer_of: group)
  end

  let_it_be(:secret) { 'a-client-secret' }
  let_it_be_with_reload(:application) do
    create(:oauth_application, :oc_pairwise, name: 'Example API', owner: owner, secret: secret)
  end

  let_it_be_with_reload(:other_application) do
    create(:oauth_application, :oc_pairwise, name: 'Other API', owner: create(:user), secret: secret)
  end

  let_it_be_with_reload(:ordinary_application) do
    create(:oauth_application, owner: owner, secret: secret, scopes: 'openid', confidential: true,
      redirect_uri: 'https://ordinary.example.com/callback')
  end

  let(:id_token_claims) { %w[iss sub aud exp iat nonce] }

  def authorize_params(application)
    { client_id: application.uid, redirect_uri: application.redirect_uri, response_type: 'code', scope: 'openid',
      state: 'the-state', nonce: 'the-nonce' }
  end

  def request_token(application, **params)
    post oauth_token_path, params: { client_id: application.uid, client_secret: secret, **params }
    expect(response).to have_gitlab_http_status(:ok)
    json_response
  end

  def sign_in_to(application)
    sign_in(user)
    post oauth_authorization_path, params: authorize_params(application)
    code = Rack::Utils.parse_query(URI(response.location).query).fetch('code')

    request_token(application, grant_type: 'authorization_code', code: code, redirect_uri: application.redirect_uri)
  end

  def claims(tokens)
    JWT.decode(tokens.fetch('id_token'), nil, false).first
  end

  def userinfo(tokens)
    get '/oauth/userinfo', headers: { 'Authorization' => "Bearer #{tokens['access_token']}" }
    json_response
  end

  def token_info(tokens)
    get '/oauth/token/info', headers: { 'Authorization' => "Bearer #{tokens['access_token']}" }
    json_response
  end

  def introspect(application, tokens)
    post '/oauth/introspect',
      params: { client_id: application.uid, client_secret: secret, token: tokens['access_token'] }
    json_response
  end

  it 'gives each provider its own stable ID and nothing else about the user', :aggregate_failures do
    first = sign_in_to(application)
    again = sign_in_to(application)
    second = sign_in_to(other_application)

    expect(claims(first).keys).to match_array(id_token_claims)
    expect(claims(first)['sub']).to eq(application.oc_pairwise_application.subject_for(user))
    expect(claims(again)['sub']).to eq(claims(first)['sub'])
    expect(claims(second)['sub']).not_to eq(claims(first)['sub'])
    expect(claims(first)['aud']).to eq(application.uid)

    expect(userinfo(first)).to eq('sub' => claims(first)['sub'])
    expect(token_info(first).keys)
      .to match_array(%w[scope expires_in application created_at scopes expires_in_seconds])
    expect(introspect(application, first).keys)
      .to match_array(%w[active scope client_id token_type iat exp])
  end

  it 'sends nothing that two providers could match', :aggregate_failures do
    seen = [application, other_application].map do |app|
      tokens = sign_in_to(app)
      [claims(tokens), userinfo(tokens), token_info(tokens), introspect(app, tokens)]
    end

    revealing = [user.name, user.username, user.email, group.path, user.to_global_id.to_s]
    seen.each { |received| expect(received.to_json).not_to include(*revealing) }

    # Equal for every user, or only the time of the request
    public_values = [application.uid, 'openid', 'the-nonce', Gitlab.config.gitlab.url, 'Bearer', true, ['openid']]
    times = %w[iat exp created_at expires_in expires_in_seconds]
    values = seen.map do |received|
      received.flat_map { |part| part.except(*times).values }.reject { |value| public_values.include?(value) }
    end

    expect(values.first & values.last).to be_empty
    expect(values.flatten).not_to include(user.id, user.id.to_s)
  end

  it 'filters the ID token that comes with a refreshed token' do
    tokens = sign_in_to(application)
    refreshed = request_token(application, grant_type: 'refresh_token', refresh_token: tokens['refresh_token'])

    expect(claims(refreshed).keys).to match_array(id_token_claims - ['nonce'])
    expect(claims(refreshed)['sub']).to eq(claims(tokens)['sub'])
  end

  it 'never issues a routable access token, which holds the user ID' do
    stub_feature_flags(routable_oauth_access_token: true)
    routable = Gitlab::DoorkeeperSecretStoring::Token::RoutableAccessToken

    expect(routable.token?(sign_in_to(ordinary_application)['access_token'])).to be(true)
    expect(routable.token?(sign_in_to(application)['access_token'])).to be(false)
  end

  it 'gives a token that nothing else accepts', :aggregate_failures do
    headers = { 'Authorization' => "Bearer #{sign_in_to(application)['access_token']}" }

    ['/api/v4/user', '/api/v4/personal_access_tokens/self', '/api/v4/iam/userinfo',
      '/api/v4/oc/access_check?method=GET&auth_access=normal'].each do |path|
      reset!
      get path, headers: headers

      expect(response.status).to be_in([401, 403]), "#{path} answered #{response.status}"
    end

    post '/api/graphql', params: { query: '{ currentUser { id } }' }, headers: headers
    expect(response.body).not_to include('gid://gitlab/User')
  end

  it 'refuses other scopes' do
    sign_in(user)

    ['read_user', 'openid email', 'api', "openid user:#{user.id}"].each do |scope|
      get oauth_authorization_path, params: authorize_params(application).merge(scope: scope)

      expect(response.location.to_s + response.body).to include('invalid').or include('scope')
      expect(response.body).not_to include('oc-pairwise-consent')
    end
  end

  it 'refuses max_age, whose answer needs the time the user signed in' do
    sign_in(user)
    get oauth_authorization_path, params: authorize_params(application).merge(max_age: 3600)

    expect(response).to have_gitlab_http_status(:redirect)
    expect(Rack::Utils.parse_query(URI(response.location).query))
      .to include('error' => 'invalid_request', 'state' => 'the-state')
  end

  it 'leaves ordinary applications as they were', :aggregate_failures do
    tokens = sign_in_to(ordinary_application)

    expect(claims(tokens)).to include('sub' => user.id.to_s, 'name' => user.name, 'auth_time' => be_present)
    expect(userinfo(tokens)).to include('sub' => user.id.to_s, 'groups' => [group.full_path])
    expect(token_info(tokens)).to include('resource_owner_id' => user.id)

    get oauth_authorization_path,
      params: authorize_params(ordinary_application).merge(max_age: 3600, prompt: 'consent')
    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to include('is requesting access to your account')
  end

  it 'says so in the discovery document' do
    get '/.well-known/openid-configuration'

    expect(json_response['subject_types_supported']).to match_array(%w[public pairwise])
  end

  describe 'the consent page' do
    let(:page) { Nokogiri::HTML(response.body).text.squish }

    it 'says what the application gets', :aggregate_failures do
      sign_in(user)
      get oauth_authorization_path, params: authorize_params(application)

      expect(page).to include('Example API gets a private ID for you')
      expect(page).to include('can see that you sign in to Example API')
      expect(page).not_to include('is requesting access to your account')
      expect(page).not_to include('group memberships')
      expect(page).not_to include('get the same ID')
    end

    it 'names the applications that share the ID' do
      create(:oauth_application, :oc_pairwise, name: 'Example Dashboard', owner: owner,
        oc_pairwise_ids_from: application.id)
      sign_in(user)
      get oauth_authorization_path, params: authorize_params(application)

      expect(page).to include('get the same ID: Example Dashboard')
    end

    it 'does not tell an admin that the application can act as one', :enable_admin_mode do
      sign_in(create(:admin))
      get oauth_authorization_path, params: authorize_params(application)

      expect(page).to include('Example API gets a private ID for you')
      expect(page).not_to include('act as an administrator')
    end
  end

  describe 'the settings pages' do
    let(:attributes) do
      { name: 'New API', redirect_uri: 'https://new.example.com/callback', confidential: '1', scopes: ['openid'],
        oc_pairwise_ids: '1' }
    end

    before do
      sign_in(owner)
    end

    it 'creates one that shares the IDs of another', :aggregate_failures do
      get user_settings_applications_path
      expect(response.body).to include('Use the same user IDs as', 'Example API')
      expect(response.body).not_to include('Other API')

      post oauth_applications_path,
        params: { authn_oauth_application: attributes.merge(oc_pairwise_ids_from: application.id) }

      created = owner.oauth_applications.find_by!(name: 'New API')
      expect(created.oc_pairwise_application.sector).to eq(application.oc_pairwise_application.sector)
      expect(response.body).to include('Yes, shared with: Example API')
    end

    it 'warns before deleting the last application that has the IDs', :enable_admin_mode, :aggregate_failures do
      warning = 'The private user IDs of this application will be lost'
      pages = [user_settings_applications_path, oauth_application_path(application)]

      pages.each do |path|
        get path
        expect(response.body.scan(warning).size).to eq(1)
      end

      create(:oauth_application, :oc_pairwise, owner: owner, oc_pairwise_ids_from: application.id)

      pages.each do |path|
        get path
        expect(response.body).not_to include(warning)
      end

      sign_in(create(:admin))
      get admin_applications_path
      expect(response.body).not_to include(warning)

      create(:oauth_application, :oc_pairwise, :without_owner)
      get admin_applications_path
      expect(response.body.scan(warning).size).to eq(1)
    end

    it 'explains why one cannot be created' do
      post oauth_applications_path, params: { authn_oauth_application: attributes.merge(confidential: '0') }

      expect(response.body).to include('must be confidential')
    end

    it 'offers no choice for one that exists' do
      get edit_oauth_application_path(application)

      expect(response.body).to include('This cannot be changed')
      expect(response.body).not_to include('authn_oauth_application[oc_pairwise_ids]')
      expect(response.body).to include('Access token lifetime')
      expect(response.body).not_to include('Members of project')
    end

    it 'creates one for a group and for the instance', :enable_admin_mode, :aggregate_failures do
      group.add_owner(owner)
      post group_settings_applications_path(group), params: { authn_oauth_application: attributes }
      expect(group.oauth_applications.find_by!(name: 'New API')).to be_oc_pairwise

      sign_in(create(:admin))
      post admin_applications_path, params: { authn_oauth_application: attributes }
      expect(Authn::OauthApplication.find_by!(name: 'New API', owner_id: nil)).to be_oc_pairwise
    end
  end
end
