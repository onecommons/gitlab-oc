# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'OAuth application access policy', feature_category: :system_access do
  let_it_be(:owner) { create(:user) }
  let_it_be_with_reload(:member) { create(:user) }
  let_it_be(:outsider) { create(:user) }
  let_it_be(:group) { create(:group, :private, owners: owner) }
  let_it_be_with_refind(:project) { create(:project, :private, group: group, developers: member) }
  let_it_be(:secret) { 'a-client-secret' }
  let_it_be(:redirect_uri) { 'https://partner.example.com/callback' }
  let_it_be_with_reload(:application) do
    create(:oauth_application, :group_owned, :with_device_code_enabled, owner: group, secret: secret,
      redirect_uri: redirect_uri, scopes: 'read_user openid', confidential: true)
  end

  let(:credentials) { { client_id: application.uid, client_secret: secret } }
  let(:authorize_params) do
    { client_id: application.uid, redirect_uri: redirect_uri, response_type: 'code', scope: 'read_user',
      state: 'the-state' }
  end

  before_all do
    create(:oc_oauth_application_access_policy, oauth_application: application,
      rules: { 'auth_project' => project.id, 'auth_project_access' => 'developer' })
  end

  def token_for(user, **attributes)
    create(:oauth_access_token, application: application, resource_owner: user, scopes: 'read_user',
      use_refresh_token: true, **attributes)
  end

  def refresh(token)
    post oauth_token_path, params: credentials.merge(grant_type: 'refresh_token',
      refresh_token: token.plaintext_refresh_token)
  end

  shared_examples 'sends the user back with access_denied' do
    it 'redirects to the application with the standard error and its state' do
      expect { authorize }.not_to change { OauthAccessGrant.count }

      expect(response).to have_gitlab_http_status(:redirect)
      expect(response.location).to start_with(redirect_uri)
      expect(Rack::Utils.parse_query(URI(response.location).query))
        .to include('error' => 'access_denied', 'state' => 'the-state')
    end
  end

  shared_examples 'tells only the user' do
    it 'shows a page with a link back, which the application does not hear about' do
      expect { authorize }.not_to change { OauthAccessGrant.count }

      expect(response).to have_gitlab_http_status(:ok)
      expect(response.body).to include('You do not have access to this application.')

      link = css_select('[data-testid="oc-return-link"]').first['href']
      expect(link).to start_with(redirect_uri)
      expect(Rack::Utils.parse_query(URI(link).query)).to include('error' => 'access_denied', 'state' => 'the-state')
    end
  end

  describe 'authorizing' do
    let(:authorize) { get oauth_authorization_path, params: authorize_params }

    context 'when the user meets the rules' do
      before do
        sign_in(member)
      end

      it 'denies them once the project is scheduled for deletion' do
        Projects::MarkForDeletionService.new(project, owner).execute
        authorize

        expect(response.body).to include('You do not have access to this application.')
      end

      it 'denies them once a group above the project is scheduled for deletion' do
        Groups::MarkForDeletionService.new(Group.find(group.id), owner).execute
        authorize

        expect(response.body).to include('You do not have access to this application.')
      end

      it 'shows the consent screen and issues a code' do
        authorize
        expect(response).to have_gitlab_http_status(:ok)
        expect(response.body).to include('Authorize')

        post oauth_authorization_path, params: authorize_params
        expect(Rack::Utils.parse_query(URI(response.location).query)).to include('code')
      end
    end

    context 'when the user does not' do
      before do
        sign_in(outsider)
      end

      it_behaves_like 'tells only the user'

      context 'when posting the consent form directly' do
        let(:authorize) { post oauth_authorization_path, params: authorize_params }

        it_behaves_like 'tells only the user'
      end

      context 'when the application is trusted' do
        before do
          application.update!(trusted: true)
        end

        it_behaves_like 'sends the user back with access_denied'
      end

      context 'when the user consented before' do
        before do
          token_for(outsider)
        end

        it_behaves_like 'sends the user back with access_denied'
      end

      it 'does not redirect to an unregistered address' do
        get oauth_authorization_path, params: authorize_params.merge(redirect_uri: 'https://evil.example.com')

        expect(response).not_to have_gitlab_http_status(:redirect)
      end

      it 'lets everyone in once the rules are cleared' do
        application.oc_access_policy.update!(rules: {})
        authorize

        expect(response.body).to include('Authorize')
      end
    end

    context 'when the user is an admin in admin mode', :enable_admin_mode do
      before do
        sign_in(create(:admin))
      end

      it_behaves_like 'tells only the user'
    end
  end

  describe 'redeeming a code' do
    let(:code) do
      sign_in(member)
      post oauth_authorization_path, params: authorize_params
      Rack::Utils.parse_query(URI(response.location).query)['code'].tap { reset! } # the application has no session
    end

    def redeem(client_secret: secret)
      post oauth_token_path, params: { client_id: application.uid, client_secret: client_secret,
                                       grant_type: 'authorization_code', code: code, redirect_uri: redirect_uri }
    end

    it 'denies a user who was removed after they authorized, and revokes their other tokens' do
      code
      token = token_for(member)
      project.team.truncate

      expect { redeem }.not_to change { OauthAccessToken.count }
      expect(json_response).to include('error' => 'invalid_grant')
      expect(token.reload).to be_revoked
    end

    it 'denies a user who was blocked after they authorized' do
      code
      member.block!
      redeem

      expect(json_response).to include('error' => 'invalid_grant')
    end

    it 'does not revoke anything for a client that is not authenticated' do
      code
      token = token_for(member)
      project.team.truncate
      redeem(client_secret: 'wrong')

      expect(json_response).to include('error' => 'invalid_client')
      expect(token.reload).not_to be_revoked
    end
  end

  describe 'refreshing' do
    it 'issues a new token to a user who still meets the rules' do
      refresh(token_for(member))

      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response).to include('access_token', 'refresh_token')
    end

    it 'denies one who no longer does, and revokes their other tokens for the application' do
      token = token_for(outsider)
      other_token = token_for(outsider)
      elsewhere = create(:oauth_access_token, resource_owner: outsider, scopes: 'read_user')
      members_token = token_for(member)

      refresh(token)

      expect(response).to have_gitlab_http_status(:bad_request)
      expect(json_response).to include('error' => 'invalid_grant')
      expect([token, other_token].map { |issued| issued.reload.revoked? }).to all(be(true))
      expect([elsewhere, members_token].map { |issued| issued.reload.revoked? }).to all(be(false))
    end

    it 'denies a blocked member' do
      token = token_for(member)
      member.block!
      refresh(token)

      expect(json_response).to include('error' => 'invalid_grant')
    end

    it 'does not revoke anything for a client that is not authenticated' do
      token = token_for(outsider)
      post oauth_token_path, params: { client_id: application.uid, client_secret: 'wrong',
                                       grant_type: 'refresh_token', refresh_token: token.plaintext_refresh_token }

      expect(json_response).to include('error' => 'invalid_client')
      expect(token.reload).not_to be_revoked
    end

    it 'applies a lifetime set after the token was issued', :freeze_time do
      token = token_for(member, expires_in: 7200)
      application.oc_access_policy.update!(access_token_ttl: 600)
      refresh(token)

      expect(json_response['expires_in']).to eq(600)
      expect(token.reload.expires_in).to eq(7200)
    end

    it 'never exceeds the lifetime set for the instance', :freeze_time do
      stub_application_setting(oauth_access_token_expires_in: 300)
      application.oc_access_policy.update!(access_token_ttl: 600)
      refresh(token_for(member, expires_in: 7200))

      expect(json_response['expires_in']).to eq(300)
    end
  end

  it 'gives the tokens issued for a code the lifetime of the policy', :freeze_time do
    application.oc_access_policy.update!(access_token_ttl: 600)
    sign_in(member)
    post oauth_authorization_path, params: authorize_params
    code = Rack::Utils.parse_query(URI(response.location).query)['code']
    post oauth_token_path, params: credentials.merge(grant_type: 'authorization_code', code: code,
      redirect_uri: redirect_uri)

    expect(json_response['expires_in']).to eq(600)
  end

  describe 'the device authorization grant' do
    before do
      allow_next_instance_of(Gitlab::Current::Organization) do |current|
        allow(current).to receive(:organization).and_return(application.organization)
      end
      device_code
    end

    let(:device_code) do
      post '/oauth/authorize_device', params: credentials.merge(scope: 'read_user')
      json_response['device_code']
    end

    let(:grant) { Doorkeeper::DeviceAuthorizationGrant::DeviceGrant.last }

    def poll
      post oauth_token_path, params: credentials.merge(
        grant_type: 'urn:ietf:params:oauth:grant-type:device_code', device_code: device_code)
    end

    def approve(user)
      sign_in(user)
      post oauth_device_authorizations_authorize_path, params: { user_code: grant.user_code }
    end

    it 'keeps a device waiting until someone enters the code' do
      poll

      expect(json_response).to include('error' => 'authorization_pending')
    end

    it 'issues a token to a user who meets the rules' do
      approve(member)
      poll

      expect(json_response).to include('access_token')
    end

    it 'tells both the user and the device about a denial' do
      approve(outsider)
      expect(flash[:alert]).to eq('You do not have access to this application.')

      expect { poll }.not_to change { OauthAccessToken.count }
      expect(json_response).to include('error' => 'access_denied')
    end

    it 'applies the rules again when the token is issued' do
      grant.update!(user_code: nil, resource_owner_id: outsider.id)
      poll

      expect(json_response).to include('error' => 'access_denied')
    end
  end

  describe 'introspection' do
    def introspect(token, client = credentials)
      post oauth_introspect_path, params: client.merge(token: token.plaintext_token)
    end

    it 'reports the token of a user who meets the rules' do
      introspect(token_for(member))

      expect(json_response).to include('active' => true)
    end

    it 'reports the token of one who does not as inactive, and revokes it' do
      token = token_for(outsider)
      introspect(token)

      expect(json_response).to eq('active' => false)
      expect(token.reload).to be_revoked
    end

    it 'lets no other application cause a revocation' do
      create(:oauth_application, uid: 'another-client', secret: 'another-secret')
      token = token_for(outsider)
      introspect(token, { client_id: 'another-client', client_secret: 'another-secret' })

      expect(json_response).to eq('active' => false)
      expect(token.reload).not_to be_revoked
    end
  end

  describe 'the settings pages' do
    let(:settings) { { auth_project: project.full_path, auth_project_access: 'reporter', access_token_ttl: '900' } }

    it 'saves and audits the rules of a group application' do
      sign_in(owner)
      get edit_group_settings_application_path(group, application)
      expect(response.body).to include('Who can sign in', 'Members of group', project.full_path)

      allow(::Gitlab::Audit::Auditor).to receive(:audit)
      expect(::Gitlab::Audit::Auditor).to receive(:audit)
        .with(hash_including(message: 'OAuth application access policy updated', author: owner,
          scope: group))
      put group_settings_application_path(group, application),
        params: { authn_oauth_application: { scopes: ['read_user'], oc_access_policy_attributes: settings } }

      expect(response).to redirect_to(group_settings_application_path(group, application))
      expect(application.reload.oc_access_policy).to have_attributes(access_token_ttl: 900,
        rules: { 'auth_project' => project.id, 'auth_project_access' => 'reporter' })
    end

    it 'shows why rules were refused, with what was entered' do
      sign_in(owner)
      put group_settings_application_path(group, application),
        params: { authn_oauth_application: {
          scopes: ['read_user'], oc_access_policy_attributes: { auth_project: 'some/where' }
        } }

      expect(response.body).to include('The project was not found', 'some/where')
    end

    it 'gives away neither the path nor the id of a project the application may not use' do
      own = create(:oauth_application, owner: outsider)
      sign_in(outsider)

      { project.id.to_s => project.full_path, project.full_path => project.id.to_s }.each do |entered, hidden|
        put oauth_application_path(own), params: { authn_oauth_application: {
          scopes: ['read_user'], oc_access_policy_attributes: { auth_project: entered }
        } }

        field = Nokogiri::HTML(response.body).at_css('#authn_oauth_application_oc_access_policy_attributes_auth_project')
        expect(field['name']).to eq('authn_oauth_application[oc_access_policy_attributes][auth_project]')
        expect(field['value']).to eq(entered)
        expect(response.body).to include('The project was not found')
        expect(response.body).not_to include(hidden) if hidden == project.full_path
      end
    end

    it 'does not show where a project went after it left the group' do
      sign_in(owner)
      project.update_columns(namespace_id: create(:group, :private).id)
      get edit_group_settings_application_path(group, application)

      field = Nokogiri::HTML(response.body).at_css('#authn_oauth_application_oc_access_policy_attributes_auth_project')
      expect(field['value']).to eq(project.id.to_s)
    end

    it 'saves and audits the rules of a user application' do
      personal = create(:project, namespace: create(:user_namespace, owner: outsider))
      own = create(:oauth_application, owner: outsider)
      sign_in(outsider)
      get edit_oauth_application_path(own)
      expect(response.body).to include('Who can sign in')
      expect(response.body).not_to include('Members of group')

      expect(::Gitlab::Audit::Auditor).to receive(:audit).with(hash_including(author: outsider))
      put oauth_application_path(own),
        params: { authn_oauth_application: {
          scopes: ['read_user'], oc_access_policy_attributes: { auth_project: personal.full_path }
        } }

      expect(own.reload.oc_access_policy.rules).to eq('auth_project' => personal.id)
    end

    it 'creates an instance application with rules', :enable_admin_mode do
      sign_in(create(:admin))
      get new_admin_application_path
      expect(response.body).to include('Who can sign in')

      post admin_applications_path, params: { authn_oauth_application: {
        name: 'Instance', redirect_uri: redirect_uri, scopes: ['read_user'],
        oc_access_policy_attributes: { auth_access: 'normal' }
      } }

      expect(Authn::OauthApplication.last.oc_access_policy.rules).to eq('auth_access' => 'normal')
    end
  end
end
