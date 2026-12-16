# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Blueprint deployments in activity feeds', feature_category: :user_profile do
  include ApiHelpers
  include GraphqlHelpers

  let_it_be(:blueprint) { create(:project, :public, name: 'Minecraft Blueprint') }
  let_it_be(:private_blueprint) { create(:project, :private, name: 'Secret Blueprint') }
  let_it_be(:private_dashboard) { create(:project, :private, name: 'Private Dashboard') }
  let_it_be(:public_dashboard) { create(:project, :public, name: 'Public Dashboard') }
  let_it_be_with_reload(:deployer) do
    create(:user, :with_namespace, developer_of: [private_dashboard, public_dashboard], reporter_of: private_blueprint)
  end

  let_it_be(:stranger) { create(:user) }

  def deploy(blueprint_project, dashboard)
    deployment = OC::Environments::BlueprintDeployment.create!(
      blueprint_project: blueprint_project, deployed_project: dashboard, finished_at: Time.current)
    EventCreateService.new.oc_deploy_blueprint(deployment, deployer)
  end

  before_all do
    deploy(blueprint, private_dashboard)
    deploy(private_blueprint, public_dashboard)
  end

  # The label's element, since its `oc_deployed` CSS class also says "deployed".
  def have_deployed_labels(count)
    have_css('.event-type', text: s_('UnfurlActivity|deployed'), count: count)
  end

  describe 'profile activity' do
    it 'names the blueprint for a viewer who can read it', :aggregate_failures do
      sign_in(deployer)

      get user_activity_path(deployer, format: :json)

      html = json_response['html']
      expect(Capybara.string(html)).to have_deployed_labels(2)
      expect(Capybara.string(html)).to have_link(blueprint.full_name).and have_link(private_blueprint.full_name)
    end

    it 'shows only what the viewer can see', :aggregate_failures do
      sign_in(stranger)

      get user_activity_path(deployer, format: :json)

      html = json_response['html']
      expect(Capybara.string(html)).to have_deployed_labels(1)
      expect(Capybara.string(html)).to have_css('.event-target-type', text: s_('UnfurlActivity|a blueprint'))
      expect(html).to include(public_dashboard.name)
      expect(html).not_to include(private_blueprint.name, private_dashboard.name, blueprint.name)
    end

    it 'shows a private deployment only as a private contribution when the deployer opts in', :aggregate_failures do
      deployer.update!(include_private_contributions: true)
      sign_in(stranger)

      get user_activity_path(deployer, format: :json)

      html = json_response['html']
      expect(html).to include(s_('Profiles|Made a private contribution'))
      expect(html).not_to include(private_dashboard.name, blueprint.name)
    end

    it 'serializes the raw feed with the dashboard as the target url' do
      sign_in(deployer)

      get user_activity_path(deployer, format: :json, type: 'raw')

      targets = json_response.pluck('target').select { |t| t['type'] == 'OC::Environments::BlueprintDeployment' }
      expect(targets.pluck('web_url')).to contain_exactly(
        Gitlab::UrlBuilder.build(private_dashboard), Gitlab::UrlBuilder.build(public_dashboard))
    end

    it 'names in the raw feed only the blueprints the viewer can read', :aggregate_failures do
      sign_in(stranger)

      get user_activity_path(deployer, format: :json, type: 'raw')

      deployments = json_response.select { |e| e.dig('target', 'type') == 'OC::Environments::BlueprintDeployment' }
      expect(deployments.pluck('resource_parent').pluck('full_name')).to contain_exactly(public_dashboard.full_name)
      expect(deployments.first).not_to have_key('oc_blueprint')
      expect(response.body).not_to include(private_blueprint.name, private_blueprint.full_path)
    end
  end

  # 19.7 serves the calendar day as JSON for the Vue event list.
  describe 'calendar day' do
    def day_deployments
      get user_calendar_activities_path(deployer, date: Time.current.to_date.iso8601)

      json_response.select { |e| e.dig('target', 'type') == 'OC::Environments::BlueprintDeployment' }
    end

    it 'names both blueprints to the deployer' do
      sign_in(deployer)

      expect(day_deployments.pluck('oc_blueprint')).to contain_exactly(
        { 'full_name' => blueprint.full_name, 'web_path' => project_path(blueprint) },
        { 'full_name' => private_blueprint.full_name, 'web_path' => project_path(private_blueprint) })
    end

    it 'shows a stranger the public deployment without its private blueprint', :aggregate_failures do
      sign_in(stranger)

      deployments = day_deployments
      expect(deployments.size).to eq(1)
      expect(deployments.first).not_to have_key('oc_blueprint')
      expect(response.body).not_to include(private_blueprint.name, private_blueprint.full_path)
    end
  end

  it 'titles the Atom entry' do
    sign_in(deployer)

    get user_path(deployer, format: :atom)

    expect(response.body).to include(format(s_('UnfurlActivity|%{author} deployed %{blueprint} at %{dashboard}'),
      author: deployer.name, blueprint: blueprint.full_name, dashboard: private_dashboard.full_name))
  end

  it "appears in the dashboard's own activity" do
    sign_in(deployer)

    get activity_project_path(private_dashboard, format: :json)

    expect(Capybara.string(json_response['html'])).to have_deployed_labels(1)
  end

  it 'lists deployments in the REST events API' do
    get api("/users/#{deployer.id}/events", deployer)

    deployments = json_response.select { |event| event['target_type'] == 'OC::Environments::BlueprintDeployment' }
    expect(deployments.pluck('action_name')).to eq(%w[oc_deployed oc_deployed])
  end

  it 'leaves the GraphQL target empty rather than failing', :aggregate_failures do
    query = graphql_query_for(:user, { username: deployer.username },
      query_graphql_field(:events, {}, 'nodes { action target { __typename } }'))

    post_graphql(query, current_user: deployer)

    created = graphql_data_at(:user, :events, :nodes).select { |node| node['action'] == 'CREATED' }
    expect(graphql_errors).to be_nil
    expect(created).to match_array(Array.new(2, { 'action' => 'CREATED', 'target' => nil }))
  end
end
