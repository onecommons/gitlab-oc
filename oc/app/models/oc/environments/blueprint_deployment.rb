# frozen_string_literal: true

module OC
  module Environments
    # OC Change -- one row per successful deployment of a blueprint.
    #
    # The same fact lives in the deployment pipeline's BLUEPRINT_PROJECT_URL
    # variable, but since 18.9 a pipeline's variables are stored as a file
    # artifact, so no query can find the pipelines carrying a given value.
    class BlueprintDeployment < ApplicationRecord
      self.table_name = 'oc_blueprint_deployments'

      belongs_to :blueprint_project, class_name: '::Project'
      belongs_to :deployed_project, class_name: '::Project'

      validates :finished_at, presence: true

      scope :for_blueprint, ->(project) { where(blueprint_project: project) }
      scope :for_blueprints, ->(ids) { where(blueprint_project_id: ids) }

      BLUEPRINT_URL_VARIABLE = 'BLUEPRINT_PROJECT_URL'
      # Set by Projects::UnfurlDeploymentsController, whose pipelines run as the
      # dashboard's bot.
      DEPLOYED_BY_VARIABLE = 'UNFURL_DEPLOYED_BY_ID'
      COUNT_DRY_RUNS_VARIABLE = 'OC_COUNT_DRY_RUN_DEPLOYMENTS'

      # Counts for a page of blueprints in one query, for the tile grid.
      def self.counts_for(blueprint_project_ids)
        for_blueprints(blueprint_project_ids).group(:blueprint_project_id).count
      end

      # The unique index on (deployed_project_id, finished_at) makes a redelivered
      # Ci::PipelineFinishedEvent a no-op, and the activity event shares the
      # transaction, so it is deduplicated with the row.
      def self.record_from(pipeline, root_url)
        blueprint, deployer = deployment_of(pipeline, root_url)
        return unless blueprint

        transaction do
          deployment = create!(blueprint_project: blueprint, deployed_project: pipeline.project,
            finished_at: pipeline.finished_at || Time.current)
          ::EventCreateService.new.oc_deploy_blueprint(deployment, deployer) if deployer
          deployment
        end
      rescue ActiveRecord::RecordNotUnique
        nil
      end

      # [blueprint, deployer] when pipeline is a deployment to record, else nil.
      # Naming a project the deployer cannot read records nothing, so it reveals
      # nothing either; with nobody credited, the pipeline's own user is asked.
      def self.deployment_of(pipeline, root_url)
        return unless real_deploy?(pipeline)

        blueprint = blueprint_for(blueprint_url(pipeline), root_url)
        return unless blueprint

        deployer = deployer_for(pipeline)
        return unless ::Ability.allowed?(deployer || pipeline.user, :read_project, blueprint)

        [blueprint, deployer]
      end

      # Undeploys, dry runs and mock deploys come through the same controller
      # with the same variables. One with no WORKFLOW may predate it.
      def self.real_deploy?(pipeline)
        workflow = variable_value(pipeline, 'WORKFLOW')
        return false unless workflow.blank? || workflow == 'deploy'
        return false if variable_value(pipeline, 'UNFURL_MOCK_DEPLOY').present?
        return true if count_dry_runs?

        variable_value(pipeline, 'EXTRA_WORKFLOW_ARGS').to_s.split.exclude?('--dryrun')
      end

      # For a development instance, whose e2e deploys are all dry runs;
      # oc/support/ci/instance_settings.rb sets it. Never set on unfurl.cloud.
      def self.count_dry_runs?
        ::Ci::InstanceVariable.all_cached.find { |variable| variable.key == COUNT_DRY_RUNS_VARIABLE }&.value == 'true'
      end

      def self.blueprint_url(pipeline)
        variable_value(pipeline, BLUEPRINT_URL_VARIABLE)
      end

      # #variables is an Array read from the pipeline's artifact, or for a
      # pipeline from before 18.9, its Ci::PipelineVariable rows.
      def self.variable_value(pipeline, key)
        pipeline.variables.find { |variable| variable.key == key }&.value
      end

      # The blueprint a deployment pipeline names, when it is a project here. A
      # blueprint on another instance has no local project and is not counted.
      def self.blueprint_for(url, root_url)
        return if url.blank?

        path = url.delete_prefix(root_url.to_s).delete_prefix('/').delete_suffix('.git')
        return if path.blank?

        # Bare `Project` inside module OC resolves to OC::Project.
        ::Project.find_by_full_path(path)
      end

      # The stamp counts only on a bot run (a redeploy runs as the person, copying
      # it) and only for someone who could have deployed. Whoever holds the bot's
      # token can forge it; accepted while a dashboard has one member.
      def self.deployer_for(pipeline)
        # A retried job ran as whoever retried it, which neither user records.
        return if pipeline.statuses.retried.exists?
        return pipeline.user if pipeline.user&.human?

        user_id = variable_value(pipeline, DEPLOYED_BY_VARIABLE)
        user = ::User.find_by_id(user_id) if user_id.present?
        user if user && ::Ability.allowed?(user, :create_pipeline, pipeline.project)
      end

      def resource_parent
        deployed_project
      end
    end
  end
end
