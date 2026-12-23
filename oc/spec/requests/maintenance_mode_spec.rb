# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Maintenance mode', :with_current_organization, feature_category: :backup_restore do
  include GraphqlHelpers
  include ApiHelpers

  let_it_be(:user) { create(:user) }

  let(:echo) { graphql_mutation(:echo_create, { messages: ['hi'], errors: [] }) }

  # The read-only filter answers a refused page write with a 301 back.
  def refused?
    response.status == 301
  end

  it 'is off by default' do
    expect(Gitlab::Database.read_only?).to be(false)

    post_graphql_mutation(echo, current_user: user)

    expect(graphql_errors).to be_nil
  end

  context 'when on' do
    before do
      stub_application_setting(maintenance_mode: true)
    end

    it 'makes the instance read-only' do
      expect(Gitlab::Database.read_only?).to be(true)
    end

    it 'refuses GraphQL mutations but answers queries' do
      post_graphql_mutation(echo, current_user: user)
      expect(graphql_errors).to include(a_hash_including('message' => /read-only instance/))

      post_graphql('{ currentUser { username } }', current_user: user)
      expect(graphql_data_at(:current_user, :username)).to eq(user.username)
    end

    it 'refuses REST writes' do
      post api('/projects', user), params: { name: 'blocked' }, as: :json

      expect(response).to have_gitlab_http_status(:forbidden)
      expect(json_response['message']).to match(/read-only instance/)
    end

    it 'refuses signing up' do
      expect do
        post user_registration_path, params: { user: attributes_for(:user).slice(:username, :email, :password) }
      end.not_to change { User.count }

      expect(refused?).to be(true)
    end

    it 'lets a user sign in' do
      post user_session_path, params: { user: { login: user.username, password: user.password } }

      expect(refused?).to be(false)
      expect(controller.current_user).to eq(user)
    end

    it 'lets an SSO sign-in start' do
      post '/users/auth/github'

      expect(refused?).to be(false)
    end

    it 'finds an SSO user but creates none' do
      stub_omniauth_setting(allow_single_sign_on: ['github'])
      create(:identity, user: user, provider: 'github', extern_uid: 'known')
      sso = ->(uid) do
        Gitlab::Auth::OAuth::User.new(
          OmniAuth::AuthHash.new(provider: 'github', uid: uid, info: { email: "#{uid}@example.com", name: uid }))
      end

      expect(sso.call('known').gl_user).to eq(user)
      expect(sso.call('newcomer').gl_user).to be_nil

      stub_application_setting(maintenance_mode: false)
      expect(sso.call('newcomer').gl_user).to be_new_record
    end

    it 'says so on every page' do
      sign_in(user)

      get user_settings_profile_path

      expect(response.body).to include('You are on a read-only GitLab instance.')
    end

    context 'with GitLab Shell' do
      include APIInternalBaseHelpers

      let_it_be(:key) { create(:key, user: user) }
      let_it_be(:project) { create(:project, :small_repo, developers: user) }

      def shell_post(path, params)
        post api("/internal/#{path}"), params: { key_id: key.id, **params },
          headers: gitlab_shell_internal_api_request_header, as: :json
      end

      it 'lets a user fetch but not push' do
        pull(key, project)
        expect(json_response['status']).to be(true)

        push(key, project)
        expect(json_response['status']).to be(false)
        expect(json_response['message']).to eq("You can't push code to a read-only GitLab instance.")
      end

      it 'refuses the gitlab-shell commands that write' do
        expect { shell_post('personal_access_token', name: 'blocked', scopes: ['read_api']) }
          .not_to change { PersonalAccessToken.count }
        expect(response).to have_gitlab_http_status(:forbidden)
        expect(json_response['message']).to match(/read-only instance/)

        shell_post('two_factor_recovery_codes', {})
        expect(response).to have_gitlab_http_status(:forbidden)
        expect(json_response['message']).to match(/read-only instance/)

        stub_application_setting(maintenance_mode: false)
        expect { shell_post('personal_access_token', name: 'allowed', scopes: ['read_api']) }
          .to change { PersonalAccessToken.count }.by(1)
      end
    end
  end
end
