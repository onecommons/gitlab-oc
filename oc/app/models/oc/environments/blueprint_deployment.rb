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

      # Counts for a page of blueprints in one query, for the tile grid.
      def self.counts_for(blueprint_project_ids)
        for_blueprints(blueprint_project_ids).group(:blueprint_project_id).count
      end

      # The unique index on (deployed_project_id, finished_at) makes a redelivered
      # Ci::PipelineFinishedEvent a no-op, and the activity event shares the
      # transaction, so it is deduplicated with the row.
      def self.record_from(pipeline, root_url)
        blueprint = blueprint_for(blueprint_url(pipeline), root_url)
        return unless blueprint

        deployer = deployer_for(pipeline)

        transaction do
          deployment = create!(blueprint_project: blueprint, deployed_project: pipeline.project,
            finished_at: pipeline.finished_at || Time.current)
          ::EventCreateService.new.oc_deploy_blueprint(deployment, deployer) if deployer
          deployment
        end
      rescue ActiveRecord::RecordNotUnique
        nil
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

      # A redeploy from the dashboard runs as the person and copies the earlier
      # pipeline's variables, stamp included, so the stamp counts only for a bot
      # run, and only names someone who could have run the deployment.
      def self.deployer_for(pipeline)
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
