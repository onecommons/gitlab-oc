# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'A dashboard project', feature_category: :groups_and_projects do
  let(:user) { create(:user, :with_namespace) }
  let(:project) { create(:project, :repository, :private, namespace: user.namespace) }

  before do
    sign_in(user)
  end

  it 'renders the dashboard app with the data the package reads' do
    project.custom_attributes.create!(key: 'unfurl_type', value: OC::UNFURL_DASHBOARD)

    get project_path(project)

    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to include('js-table-component')
    expect(response.body).to include(project.full_path)
  end

  it 'leaves an ordinary project on the repository page' do
    project.custom_attributes.create!(key: 'unfurl_type', value: OC::REGULAR_PROJECT)

    get project_path(project)

    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).not_to include('js-table-component')
  end

  # gitlab-markup 2.1 dropped the markdown handler 1.9 had, so the fork's direct
  # call to it started returning the file unchanged -- and the package puts this
  # value in v-html, which made an unrendered readme an unsanitised one too.
  it 'renders the readme as sanitised html' do
    project.custom_attributes.create!(key: 'unfurl_type', value: OC::UNFURL_DASHBOARD)
    project.repository.update_file(
      user, 'README.md',
      "# Dashboard\n\n<img src=x onerror=alert(1)>\n",
      message: 'readme', branch_name: project.default_branch)

    get project_path(project)

    readme = Nokogiri::HTML(response.body).at_css('#js-table-component')['data-readme']

    expect(readme).to include('<h1')
    expect(readme).not_to include('# Dashboard')
    expect(readme).not_to include('onerror')
  end

  it 'does not classify while rendering' do
    expect { get project_path(project) }.not_to change { project.custom_attributes.count }
  end

  describe 'startup calls' do
    def startup_calls
      json = response.body[/gl\.startup_calls = (\{.*?\});/, 1]
      json ? Gitlab::Json.safe_parse(json).keys : []
    end

    def dashboard_branch(id)
      Nokogiri::HTML(response.body).at_css(id)['data-dashboard-branch']
    end

    let(:api_path) { "/api/v4/projects/#{ERB::Util.url_encode(project.full_path)}" }

    before do
      project.custom_attributes.create!(key: 'unfurl_type', value: OC::UNFURL_DASHBOARD)
    end

    it 'requests what the dashboard app always reads' do
      get project_path(project)

      expect(startup_calls).to contain_exactly(
        '/api/v4/user', '/api/v4/unfurl_access_token', api_path,
        "#{api_path}/repository/branches", "/#{project.full_path}/-/variables")
      expect(dashboard_branch('#js-table-component')).to eq(project.default_branch)
    end

    it 'names only endpoints that answer the same session' do
      get project_path(project)

      startup_calls.each do |path|
        get path, headers: { 'X-Requested-With' => 'XMLHttpRequest' }

        expect(response).to have_gitlab_http_status(:ok), path
      end
    end

    it 'leaves out what the viewer cannot read' do
      project.update!(visibility_level: Gitlab::VisibilityLevel::PUBLIC)
      project.project_feature.update!(
        repository_access_level: ProjectFeature::PRIVATE, merge_requests_access_level: ProjectFeature::PRIVATE,
        builds_access_level: ProjectFeature::PRIVATE)
      sign_in(create(:user))

      get project_path(project)

      expect(startup_calls).to contain_exactly('/api/v4/user', '/api/v4/unfurl_access_token', api_path)
      expect(dashboard_branch('#js-table-component')).to be_nil
    end

    it 'makes none for an anonymous visitor' do
      project.update!(visibility_level: Gitlab::VisibilityLevel::PUBLIC)
      sign_out(user)

      get project_path(project)

      expect(response).to have_gitlab_http_status(:ok)
      expect(startup_calls).to be_empty
    end

    context 'on a blueprint overview' do
      let_it_be(:blueprint) { create(:project, :public, :repository) }

      let(:project) { create(:project, :repository, :private, namespace: user.namespace, path: 'dashboard') }
      let(:blueprint_branches) do
        "/api/v4/projects/#{ERB::Util.url_encode(blueprint.full_path)}/repository/branches"
      end

      it "requests the user's own dashboard" do
        project.repository.create_branch('trunk')
        project.change_head('trunk')

        get project_overview_path(blueprint)

        expect(startup_calls).to include(api_path, "#{api_path}/repository/branches")
        expect(startup_calls).not_to include(blueprint_branches)
        expect(dashboard_branch('#js-oc-project-overview')).to eq('trunk')
      end

      it 'adds the blueprint for a draft' do
        get project_overview_path(blueprint, vueroute: "deployment-drafts/#{project.full_path}/env/draft")

        expect(startup_calls).to include(api_path, blueprint_branches)
      end

      it "makes none for a draft in someone else's dashboard" do
        get project_overview_path(blueprint, vueroute: 'deployment-drafts/other/dashboard/env/draft')

        expect(startup_calls).to be_empty
        expect(dashboard_branch('#js-oc-project-overview')).to be_nil
      end

      it 'makes none for a user without a dashboard' do
        sign_in(create(:user, :with_namespace))

        get project_overview_path(blueprint)

        expect(startup_calls).to be_empty
      end
    end
  end
end
