# frozen_string_literal: true

require 'spec_helper'

# Signs one user in to two providers and looks at everything each of them gets.
RSpec.describe 'OAuth applications with private user IDs', feature_category: :system_access do
  include ApiHelpers

  let_it_be(:owner) { create(:user) }
  let_it_be(:group) { create(:group, name: 'visible-group') }
  let_it_be_with_reload(:user) do
    create(:user, name: 'Visible Person', username: 'visible-username', public_email: '', created_at: 1.month.ago,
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

  it 'does not load the profile that it leaves out' do
    tokens = sign_in_to(application)
    expect(Doorkeeper::OpenidConnect::ClaimsBuilder).not_to receive(:generate)

    userinfo(tokens)
    request_token(application, grant_type: 'refresh_token', refresh_token: tokens['refresh_token'])
  end

  it 'does not say what state the organization of the user is in', :aggregate_failures do
    tokens = [application, ordinary_application].map { |app| [app, sign_in_to(app)] }
    allow_next_found_instance_of(Organizations::Organization) do |organization|
      allow(organization).to receive_messages(under_maintenance?: true, maintenance_time_bounded?: false,
        maintenance_message: 'This organization is unavailable.')
    end

    answers = tokens.map do |app, received|
      post oauth_token_path, params: { client_id: app.uid, client_secret: secret, grant_type: 'refresh_token',
                                       refresh_token: received['refresh_token'] }
      [response.status, json_response['error_description']]
    end

    expect(answers).to eq([[503, 'Try again later.'], [403, 'This organization is unavailable.']])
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
      sign_in(create(:admin, created_at: 1.month.ago))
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

    it 'offers private user IDs only when the flag is on', :aggregate_failures do
      get user_settings_applications_path
      expect(response.body).to include('oc-pairwise-ids')

      stub_feature_flags(oc_pairwise_oauth_applications: false)
      get user_settings_applications_path
      expect(response).to have_gitlab_http_status(:ok)
      expect(response.body).not_to include('oc-pairwise-ids')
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

  describe 'a token whose application is gone' do
    let!(:tokens) { sign_in_to(application) }

    it 'is refused, whatever kind of application it was', :aggregate_failures do
      ordinary = sign_in_to(ordinary_application)
      paths = %w[/oauth/userinfo /oauth/token/info]
      reset!
      # What a refresh that races with the deletion leaves behind
      Authn::OauthApplication.where(id: [application.id, ordinary_application.id]).delete_all

      [tokens, ordinary].each do |leftover|
        paths.each do |path|
          get path, headers: { 'Authorization' => "Bearer #{leftover['access_token']}" }

          expect(response).to have_gitlab_http_status(:unauthorized)
          expect(response.body).not_to match(/#{user.name}|#{user.username}|resource_owner_id/)
        end
      end
    end

    it 'gets no claims when the application goes away during the request', :aggregate_failures do
      token = OauthAccessToken.by_token(tokens['access_token'])
      token.application
      Authn::OauthApplication.where(id: application.id).delete_all

      error = OC::Authn::OauthPairwiseApplication::MissingError
      expect { Doorkeeper::OpenidConnect::UserInfo.new(token).claims }.to raise_error(error)
      expect { Doorkeeper::OpenidConnect::IdToken.new(token).claims }.to raise_error(error)
      expect(token.as_json).not_to include(:resource_owner_id)
    end
  end

  it 'deletes tokens and codes that were created while the application was deleted' do
    application.define_singleton_method(:destroy_row) do
      super().tap do
        attributes = { application_id: id, resource_owner_id: owner_id, organization_id: organization_id }
        OauthAccessToken.create!(**attributes, scopes: 'openid', expires_in: 2.hours)
      end
    end

    application.destroy!

    expect(OauthAccessToken.where(application_id: application.id)).to be_empty
  end

  describe 'outside the sign-in endpoints' do
    let_it_be(:public_project) { create(:project, :public, :repository) }

    let(:tokens) { sign_in_to(application).tap { reset! } }

    def git(tokens)
      get "/#{public_project.full_path}.git/info/refs?service=git-upload-pack", headers: {
        'Authorization' => ActionController::HttpAuthentication::Basic
          .encode_credentials('oauth2', tokens['access_token'])
      }
    end

    it 'does not name a user who has yet to accept the terms', :aggregate_failures do
      tokens
      stub_application_setting(enforce_terms: true)
      create(:term)

      get '/api/v4/user', headers: { 'Authorization' => "Bearer #{tokens['access_token']}" }
      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(response.body).not_to include(user.username)

      git(tokens)
      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(response.body).not_to include(user.username)
    end

    it 'does not count the requests of two providers together', :clean_gitlab_redis_rate_limiting do
      second = sign_in_to(other_application)
      reset!
      stub_application_setting(throttle_authenticated_api_enabled: true)

      userinfo(tokens)
      userinfo(second)

      expect(response.headers.to_h.keys.grep(/ratelimit/i)).to be_empty
    end
  end

  it 'refuses a user who can no longer sign in', :aggregate_failures do
    tokens = sign_in_to(application)
    user.block!

    get '/oauth/userinfo', headers: { 'Authorization' => "Bearer #{tokens['access_token']}" }
    expect(response).to have_gitlab_http_status(:unauthorized)

    post oauth_token_path, params: { client_id: application.uid, client_secret: secret,
                                     grant_type: 'refresh_token', refresh_token: tokens['refresh_token'] }
    expect(response).to have_gitlab_http_status(:bad_request)
    expect(json_response['error']).to eq('invalid_grant')
  end

  describe 'consent' do
    before do
      sign_in_to(application)
      sign_in_to(ordinary_application)
    end

    it 'is asked for again each time', :aggregate_failures do
      get oauth_authorization_path, params: authorize_params(application)
      expect(response.body).to include('oc-pairwise-consent')
      expect(response.body).not_to include('code=')

      get oauth_authorization_path, params: authorize_params(ordinary_application)
      expect(response.body).to include('code=')
    end

    it 'cannot be skipped with prompt=none', :aggregate_failures do
      get oauth_authorization_path, params: authorize_params(application).merge(prompt: 'none')
      expect(response.location).to include('error=consent_required')
      expect(response.location).not_to include('code=')

      get oauth_authorization_path, params: authorize_params(ordinary_application).merge(prompt: 'none')
      expect(response.location.to_s + response.body).to include('code=')
    end
  end

  describe 'who can sign in' do
    let(:params) { authorize_params(application) }
    let(:page) { Nokogiri::HTML(response.body) }
    let(:return_link) { page.at_css('[data-testid="oc-return-link"]')['href'] }

    def deny_consent
      delete oauth_authorization_path, params: params
      response.location
    end

    shared_examples 'refuses the user without telling the application' do |reason|
      it 'explains it to the user before the consent page', :aggregate_failures do
        get oauth_authorization_path, params: params

        expect(response).to have_gitlab_http_status(:ok)
        expect(page.text.squish).to include(reason)
        expect(response.body).not_to include('oc-pairwise-consent')
      end

      it 'answers a user who returns like one who denies consent', :aggregate_failures do
        get oauth_authorization_path, params: params

        expect(return_link).to include('error=access_denied', 'state=the-state')
        expect(return_link).to eq(deny_consent)
      end

      it 'issues no code when the consent form is posted directly', :aggregate_failures do
        expect { post oauth_authorization_path, params: params }.not_to change { OauthAccessGrant.count }

        expect(response).to have_gitlab_http_status(:ok)
        expect(page.text.squish).to include(reason)
      end

      it 'answers prompt=none as it does for everyone' do
        get oauth_authorization_path, params: params.merge(prompt: 'none')
        refused = response.location

        sign_in(create(:user, created_at: 1.month.ago))
        get oauth_authorization_path, params: params.merge(prompt: 'none')

        expect(refused).to include('error=consent_required')
        expect(refused).to eq(response.location)
      end

      it 'does not affect an ordinary application' do
        post oauth_authorization_path, params: authorize_params(ordinary_application)

        expect(response.location).to include('code=')
      end
    end

    context 'when the account is too new', :freeze_time do
      before do
        user.update!(created_at: 1.day.ago + 1.second)
        sign_in(user)
      end

      it_behaves_like 'refuses the user without telling the application', 'account must be at least 1 day old'

      it 'says when the user can sign in, and lets them in from then on', :aggregate_failures do
        get oauth_authorization_path, params: params
        allowed_from = Time.zone.parse(page.at_css('time')['datetime'])
        expect(allowed_from).to eq(user.created_at + 1.day)

        travel_to(allowed_from)
        get oauth_authorization_path, params: params
        expect(response.body).to include('oc-pairwise-consent')
      end

      it 'follows the setting', :aggregate_failures do
        stub_application_setting(oc_pairwise_minimum_account_age: 0)
        get oauth_authorization_path, params: params
        expect(response.body).to include('oc-pairwise-consent')

        user.update!(created_at: 29.days.ago)
        stub_application_setting(oc_pairwise_minimum_account_age: 30)
        get oauth_authorization_path, params: params
        expect(page.text.squish).to include('must be at least 30 days old')
      end
    end

    context 'when the email address is not confirmed' do
      before do
        stub_application_setting_enum('email_confirmation_setting', 'soft')
        sign_in(user)
        user.update_columns(confirmed_at: nil, confirmation_sent_at: Time.current)
      end

      it 'explains it, and offers to send the email again', :aggregate_failures do
        get oauth_authorization_path, params: params

        expect(page.text.squish).to include("needs to know that #{user.email} is your email address")
        expect(page.at_css('[data-testid="oc-resend-link"]')['data-method']).to eq('post')
        expect(return_link).to eq(deny_consent)
      end

      it 'issues no code when the consent form is posted directly' do
        expect { post oauth_authorization_path, params: params }.not_to change { OauthAccessGrant.count }
      end
    end

    it 'lets in a user who is changing to an address that is not confirmed yet' do
      user.update!(email: 'new-address@example.com')
      expect(user.unconfirmed_email).to eq('new-address@example.com')
      sign_in(user)
      get oauth_authorization_path, params: params

      expect(response.body).to include('oc-pairwise-consent')
    end

    it 'lets only administrators change the minimum age', :aggregate_failures do
      put api('/application/settings', user), params: { oc_pairwise_minimum_account_age: 7 }
      expect(response).to have_gitlab_http_status(:forbidden)

      put api('/application/settings', create(:admin), admin_mode: true), params: { oc_pairwise_minimum_account_age: 7 }
      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response['oc_pairwise_minimum_account_age']).to eq(7)
    end

    it 'answers a code like an expired one if the user stops meeting the rules', :aggregate_failures do
      sign_in(user)
      codes = Array.new(2) do
        post oauth_authorization_path, params: params
        Rack::Utils.parse_query(URI(response.location).query).fetch('code')
      end
      OauthAccessGrant.by_token(codes.first).update!(created_at: 1.day.ago)

      answers = codes.map do |code|
        user.update!(created_at: Time.current) if code == codes.last
        post oauth_token_path, params: { client_id: application.uid, client_secret: secret, code: code,
                                         grant_type: 'authorization_code', redirect_uri: application.redirect_uri }
        [response.status, json_response, response.headers.to_h.keys]
      end

      expect(answers.first[1]['error']).to eq('invalid_grant')
      expect(answers.last).to eq(answers.first)
    end

    it 'does not end a running sign-in' do
      tokens = sign_in_to(application)
      user.update!(created_at: Time.current)
      user.update_columns(confirmed_at: nil)

      refreshed = request_token(application, grant_type: 'refresh_token', refresh_token: tokens['refresh_token'])

      expect(userinfo(refreshed)).to eq('sub' => claims(tokens)['sub'])
    end
  end

  describe 'an application that shares its IDs and is deleted' do
    let!(:successor) do
      create(:oauth_application, :oc_pairwise, name: 'Successor', owner: owner, oc_pairwise_ids_from: application.id)
    end

    let(:notice) { 'The owner may also have received the same ID in 1 application that was deleted since.' }

    it 'is still mentioned on the consent page', :aggregate_failures do
      sign_in(user)
      get oauth_authorization_path, params: authorize_params(successor)
      expect(response.body).to include('Example API')
      expect(response.body).not_to include('deleted since')

      Authn::OauthApplication.find(application.id).destroy!
      get oauth_authorization_path, params: authorize_params(successor)
      expect(response.body).to include(notice)

      third = create(:oauth_application, :oc_pairwise, owner: owner, oc_pairwise_ids_from: successor.id)
      get oauth_authorization_path, params: authorize_params(third)
      expect(response.body).to include(notice, 'Successor')
    end
  end
end
