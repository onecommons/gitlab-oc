# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Environments::BlueprintDeployment, feature_category: :continuous_delivery do
  let_it_be(:blueprint) { create(:project, :public, path: 'minecraft') } # as blueprints are
  let_it_be(:deployer) { create(:project) }

  let(:root_url) { Gitlab.config.gitlab.url }
  let(:blueprint_url) { "#{root_url}/#{blueprint.full_path}.git" }
  let(:variables) { {} }
  let(:pipeline) { create_pipeline }

  # Stored as Ci::CreatePipelineService has stored them since 18.9, so set
  # them before the pipeline is first used.
  def create_pipeline(**attributes)
    create(:ci_pipeline, **{ project: deployer, finished_at: Time.current }.merge(attributes)).tap do |pipeline|
      variables_attributes = variables.map { |key, value| { key: key, value: value } }
      Gitlab::Ci::Pipeline::Build::PipelineVariablesArtifactBuilder.new(pipeline, variables_attributes).run
      pipeline.save!
    end
  end

  def add_blueprint_variable(value)
    variables[described_class::BLUEPRINT_URL_VARIABLE] = value
  end

  describe '.blueprint_for' do
    it 'resolves a url on this instance to its project' do
      expect(described_class.blueprint_for(blueprint_url, root_url)).to eq(blueprint)
    end

    it 'ignores a blueprint hosted somewhere else' do
      expect(described_class.blueprint_for("https://elsewhere.test/#{blueprint.full_path}.git", root_url)).to be_nil
    end

    it 'ignores a blank or pathless url' do
      expect(described_class.blueprint_for(nil, root_url)).to be_nil
      expect(described_class.blueprint_for(root_url, root_url)).to be_nil
    end
  end

  describe '.record_from' do
    it 'records the deployment against the blueprint' do
      add_blueprint_variable(blueprint_url)

      expect { described_class.record_from(pipeline, root_url) }
        .to change { described_class.for_blueprint(blueprint).count }.by(1)

      record = described_class.for_blueprint(blueprint).last
      expect(record.deployed_project).to eq(deployer)
      expect(record.finished_at).to be_within(1.second).of(pipeline.finished_at)
    end

    it 'is a no-op for a pipeline that names no blueprint' do
      expect { described_class.record_from(pipeline, root_url) }
        .not_to change { described_class.count }
    end

    it 'counts a redelivered event once' do
      add_blueprint_variable(blueprint_url)
      described_class.record_from(pipeline, root_url)

      expect { described_class.record_from(pipeline, root_url) }
        .not_to change { described_class.count }
    end

    it 'reads the variable as the 15.11 fork stored it' do
      variable = Ci::PipelineVariable.new(pipeline: pipeline, project_id: pipeline.project_id,
        key: described_class::BLUEPRINT_URL_VARIABLE)
      variable.variable_type = 'unencrypted_var'
      variable.value = blueprint_url
      variable.save!

      expect { described_class.record_from(pipeline, root_url) }
        .to change { described_class.for_blueprint(blueprint).count }.by(1)
    end

    describe 'what counts as a deployment' do
      before do
        add_blueprint_variable(blueprint_url)
      end

      it 'counts a deploy, including one that checks first' do
        variables.merge!('WORKFLOW' => 'deploy', 'EXTRA_WORKFLOW_ARGS' => '--check')

        expect { described_class.record_from(pipeline, root_url) }.to change { described_class.count }.by(1)
      end

      where(:name, :extra) do
        [
          ['an undeploy', { 'WORKFLOW' => 'undeploy' }],
          ['a dry run', { 'WORKFLOW' => 'deploy', 'EXTRA_WORKFLOW_ARGS' => '--check --dryrun' }],
          ['a mock deploy', { 'WORKFLOW' => 'deploy', 'UNFURL_MOCK_DEPLOY' => 'true' }]
        ]
      end

      with_them do
        it 'does not count it' do
          variables.merge!(extra)

          expect { described_class.record_from(pipeline, root_url) }.not_to change { described_class.count }
        end
      end

      it 'counts a dry run on an instance that asks for it, as a development one does' do
        create(:ci_instance_variable, key: described_class::COUNT_DRY_RUNS_VARIABLE, value: 'true')
        variables.merge!('WORKFLOW' => 'deploy', 'EXTRA_WORKFLOW_ARGS' => '--dryrun')

        expect { described_class.record_from(pipeline, root_url) }.to change { described_class.count }.by(1)
      end

      it 'does not count a blueprint the person who ran it cannot read, so it reveals nothing about it' do
        hidden = create(:project, :private)
        variables[described_class::BLUEPRINT_URL_VARIABLE] = "#{root_url}/#{hidden.full_path}.git"
        run_by_outsider = create_pipeline(user: create(:user))

        expect { described_class.record_from(run_by_outsider, root_url) }.not_to change { described_class.count }
      end
    end

    describe 'the activity event' do
      let_it_be(:deployer_user) { create(:user, developer_of: deployer) }
      let_it_be(:bot) { create(:user, :project_bot, maintainer_of: deployer) }

      let(:pipeline) { create_pipeline(user: bot, finished_at: 1.hour.ago) }
      let(:deployment_events) { Event.oc_for_blueprint_deployment }

      # As Projects::UnfurlDeploymentsController stamps it.
      def stamp(user)
        variables[described_class::DEPLOYED_BY_VARIABLE] = user.id.to_s
      end

      before do
        add_blueprint_variable(blueprint_url)
      end

      it 'credits the user a bot-run deployment was stamped with', :aggregate_failures do
        stamp(deployer_user)

        expect { described_class.record_from(pipeline, root_url) }.to change { deployment_events.count }.by(1)

        event = deployment_events.last
        expect(event.author).to eq(deployer_user)
        expect(event.project).to eq(deployer)
        expect(event.target).to eq(described_class.for_blueprint(blueprint).last)
        expect(event).to be_created_action
        # Dated when the deployment finished, not when the worker got to it.
        expect(event.created_at).to be_within(1.second).of(pipeline.finished_at)
      end

      it 'credits nobody when a job was retried, though the deployment still counts' do
        stamp(deployer_user)
        create(:ci_build, :retried, pipeline: pipeline)

        expect { described_class.record_from(pipeline, root_url) }
          .to change { described_class.count }.by(1)
          .and not_change { deployment_events.count }
      end

      it 'is recorded once for a redelivered event' do
        stamp(deployer_user)
        described_class.record_from(pipeline, root_url)

        expect { described_class.record_from(pipeline, root_url) }.not_to change { deployment_events.count }
      end

      it 'is skipped, but the deployment still counted, when nobody is named' do
        expect { described_class.record_from(pipeline, root_url) }
          .to change { described_class.count }.by(1)
          .and not_change { deployment_events.count }
      end

      it 'is skipped for a named user who could not have run the deployment' do
        stamp(create(:user))

        expect { described_class.record_from(pipeline, root_url) }
          .to change { described_class.count }.by(1)
          .and not_change { deployment_events.count }
      end

      context 'when a person runs the pipeline' do
        let(:pipeline) { create_pipeline(user: deployer_user) }

        it 'credits them, not a stamp copied from an earlier deployment' do
          stamp(create(:user, maintainer_of: deployer))

          described_class.record_from(pipeline, root_url)

          expect(deployment_events.last.author).to eq(deployer_user)
        end
      end
    end
  end

  it 'reads back through the project as a deployment count' do
    add_blueprint_variable(blueprint_url)
    described_class.record_from(pipeline, root_url)

    expect(blueprint.blueprint_deployment_count).to eq(1)
    expect(deployer.blueprint_deployment_count).to eq(0)
  end
end
