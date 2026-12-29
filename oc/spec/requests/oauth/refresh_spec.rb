# frozen_string_literal: true

require 'spec_helper'

# Applications ask regularly whether a user may still be signed in, and take only invalid_grant as a no
RSpec.describe 'Refreshing a token', feature_category: :system_access do
  include_context 'rack attack cache store'

  let_it_be_with_reload(:user) { create(:user) }
  let_it_be_with_reload(:application) { create(:oauth_application, scopes: 'openid api') }

  let!(:token) do
    create(:oauth_access_token, resource_owner: user, application: application, scopes: 'openid',
      use_refresh_token: true)
  end

  def refresh
    post oauth_token_path, params: { grant_type: 'refresh_token', refresh_token: token.plaintext_refresh_token,
                                     client_id: application.uid, client_secret: application.plaintext_secret }
  end

  it 'works for an active user' do
    refresh

    expect(response).to have_gitlab_http_status(:ok)
  end

  { block: :blocked, ban: :banned, deactivate: :deactivated }.each do |event, state|
    it "is refused for a #{state} user, until they're active again", :aggregate_failures do
      user.public_send(:"#{event}!")
      refresh
      expect(response).to have_gitlab_http_status(:bad_request)
      expect(json_response['error']).to eq('invalid_grant')

      event == :ban ? user.unban! : user.activate!
      refresh
      expect(response).to have_gitlab_http_status(:ok)
    end
  end

  it 'keeps the token of a blocked user for an application with access rules', :aggregate_failures do
    project = create(:project, :in_group, developers: user)
    application.update!(owner: project.group)
    create(:oc_oauth_application_access_policy, oauth_application: application,
      rules: { 'auth_project' => project.id, 'auth_project_access' => 'developer' })
    user.block!
    refresh
    expect(json_response['error']).to eq('invalid_grant')

    user.activate!
    refresh
    expect(response).to have_gitlab_http_status(:ok)
  end

  it 'does not look like a refusal at a rate limit', :aggregate_failures do
    stub_application_setting(throttle_unauthenticated_api_enabled: true,
      throttle_unauthenticated_api_requests_per_period: 1, throttle_unauthenticated_api_period_in_seconds: 10_000)
    post oauth_token_path
    refresh

    expect(response).to have_gitlab_http_status(:too_many_requests)
    expect(response.body).not_to include('invalid_grant')
  end
end
