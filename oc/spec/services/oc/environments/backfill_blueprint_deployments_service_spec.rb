# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Environments::BackfillBlueprintDeploymentsService, feature_category: :continuous_delivery do
  let_it_be(:blueprint) { create(:project, :public) } # as blueprints are
  let_it_be(:dashboard) { create(:project) }

  let(:root_url) { Gitlab.config.gitlab.url }
  let(:blueprint_url) { "#{root_url}/#{blueprint.full_path}.git" }
  let(:url_key) { OC::Environments::BlueprintDeployment::BLUEPRINT_URL_VARIABLE }

  subject(:backfill) { described_class.new(root_url).execute }

  def create_pipeline(status: :success, finished_at: 1.day.ago)
    create(:ci_pipeline, project: dashboard, status: status, finished_at: finished_at)
  end

  # As the 15.11 fork stored it, in the clear, which is what an upgraded
  # instance has.
  def deployed_on_15_11(url = blueprint_url, **attributes)
    create_pipeline(**attributes).tap do |pipeline|
      variable = Ci::PipelineVariable.new(pipeline: pipeline, project_id: pipeline.project_id, key: url_key)
      variable.variable_type = 'unencrypted_var'
      variable.value = url
      variable.save!
    end
  end

  def deployed_since_18_9(url = blueprint_url, workflow: nil, **attributes)
    variables = [{ key: url_key, value: url }]
    variables << { key: 'WORKFLOW', value: workflow } if workflow

    create_pipeline(**attributes).tap do |pipeline|
      Gitlab::Ci::Pipeline::Build::PipelineVariablesArtifactBuilder.new(pipeline, variables).run
      pipeline.save!
    end
  end

  it 'skips what the recorder would, such as an undeploy', :aggregate_failures do
    deployed_since_18_9(workflow: 'undeploy')

    expect(backfill.payload).to include(scanned: 1, skipped: 1)
    expect(OC::Environments::BlueprintDeployment.count).to eq(0)
  end

  it 'records successful deployments however their variables were stored', :aggregate_failures do
    deployed_on_15_11(finished_at: 2.days.ago)
    deployed_since_18_9(finished_at: 1.day.ago)

    expect(backfill.payload).to include(scanned: 2, recorded: 2)
    expect(blueprint.blueprint_deployment_count).to eq(2)
    expect(OC::Environments::BlueprintDeployment.pluck(:deployed_project_id)).to all(eq(dashboard.id))
  end

  it 'skips failed pipelines, pipelines that deploy nothing, and blueprints hosted elsewhere', :aggregate_failures do
    deployed_on_15_11(status: :failed)
    create_pipeline
    deployed_on_15_11("https://elsewhere.test/#{blueprint.full_path}.git", finished_at: 2.days.ago)

    expect(backfill.payload).to include(scanned: 2, skipped: 1)
    expect(OC::Environments::BlueprintDeployment.count).to eq(0)
  end

  it 'records nothing twice', :aggregate_failures do
    deployed_on_15_11
    described_class.new(root_url).execute

    expect { backfill }.not_to change { OC::Environments::BlueprintDeployment.count }
    expect(backfill.payload).to include(recorded: 0, already_recorded: 1)
  end
end
