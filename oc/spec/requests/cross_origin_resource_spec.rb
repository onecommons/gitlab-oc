# frozen_string_literal: true

require 'spec_helper'

# An <img> on another site must not tell that site whether its visitor is a member.
RSpec.describe 'Pictures that only members can see', feature_category: :system_access do
  let_it_be(:user) { create(:user) }
  let_it_be_with_reload(:private_group) { create(:group, :private, developers: user) }
  let_it_be_with_reload(:public_group) { create(:group, :public) }
  let_it_be_with_reload(:private_project) { create(:project, :private, :repository, developers: user) }
  let_it_be_with_reload(:public_project) { create(:project, :public, :repository, developers: user) }

  before do
    # Not in let_it_be: uploaded files are removed after each example
    [private_group, public_group, private_project, public_project].each do |resource|
      resource.update!(avatar: fixture_file_upload('spec/fixtures/dk.png'))
    end
    sign_in(user)
  end

  def policy
    response.headers['Cross-Origin-Resource-Policy']
  end

  def raw_path(project)
    project_raw_path(project, 'master/files/images/logo-black.png')
  end

  it 'are kept from other sites', :aggregate_failures do
    [
      private_group.avatar.url, private_project.avatar.url, raw_path(private_project),
      "/api/v4/projects/#{private_project.id}/avatar", "/api/v4/groups/#{private_group.id}/avatar"
    ].each do |path|
      get path

      expect(response).to have_gitlab_http_status(:ok), path
      expect(policy).to eq('same-origin'), path
    end
  end

  it 'leaves public pictures alone', :aggregate_failures do
    [
      public_group.avatar.url, public_project.avatar.url, raw_path(public_project),
      "/api/v4/projects/#{public_project.id}/avatar", "/api/v4/groups/#{public_group.id}/avatar"
    ].each do |path|
      get path

      expect(response).to have_gitlab_http_status(:ok), path
      expect(policy).to be_nil, path
    end
  end

  it 'covers a public project whose repository is for members only', :aggregate_failures do
    public_project.project_feature.update!(repository_access_level: ProjectFeature::PRIVATE,
      merge_requests_access_level: ProjectFeature::PRIVATE, builds_access_level: ProjectFeature::PRIVATE)

    get raw_path(public_project)

    expect(response).to have_gitlab_http_status(:ok)
    expect(policy).to eq('same-origin')
  end
end
