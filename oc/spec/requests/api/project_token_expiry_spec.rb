# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Creating a project access token without an expiry', feature_category: :system_access do
  include ApiHelpers

  let_it_be(:user) { create(:user) }
  let_it_be(:project) { create(:project, maintainers: user) }

  let(:name) { ::OC::PROJECT_TOKEN_NAME }
  let(:params) { { name: name, scopes: ['api'] } }
  let(:created_token) { PersonalAccessToken.find(json_response['id']) }

  subject(:create_token) { post api("/projects/#{project.id}/access_tokens", user), params: params }

  before do
    stub_application_setting(require_personal_access_token_expiry: true)
    stub_feature_flags(allow_resource_access_token_creation_without_expiry_date: false)
  end

  shared_examples 'a deployment token with no expiry' do
    it 'gives the deployment token no expiry' do
      create_token

      expect(response).to have_gitlab_http_status(:created)
      expect(json_response['expires_at']).to be_nil
      expect(created_token.expires_at).to be_nil
      expect(created_token).to be_active
    end
  end

  it_behaves_like 'a deployment token with no expiry'

  context 'when upstream lets a request omit the date' do
    before do
      stub_feature_flags(allow_resource_access_token_creation_without_expiry_date: true)
    end

    it_behaves_like 'a deployment token with no expiry'
  end

  context 'when the request sends a date' do
    let(:params) { super().merge(expires_at: 30.days.from_now.to_date) }

    it 'keeps it' do
      create_token

      expect(response).to have_gitlab_http_status(:created)
      expect(created_token.expires_at).to eq(30.days.from_now.to_date)
    end
  end

  context 'with any other name' do
    let(:name) { 'ordinary' }

    it 'still requires a date' do
      create_token

      expect(response).to have_gitlab_http_status(:bad_request)
    end
  end

  it "still dates a person's own token of the same name" do
    response = PersonalAccessTokens::CreateService.new(
      current_user: user, target_user: user, organization_id: user.organization_id, params: params
    ).execute

    expect(response).to be_success
    expect(response.payload[:personal_access_token].expires_at).to be_present
  end
end
