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

      # Counts for a page of blueprints in one query, for the tile grid.
      def self.counts_for(blueprint_project_ids)
        for_blueprints(blueprint_project_ids).group(:blueprint_project_id).count
      end

      # Records a finished deployment pipeline, if it names a blueprint here.
      #
      # The unique index on (deployed_project_id, finished_at) is what makes a
      # redelivered event a no-op: Ci::PipelineFinishedEvent is delivered at
      # least once, and a redelivery carries the same timestamp.
      def self.record_from(pipeline, root_url)
        blueprint = blueprint_for(blueprint_url(pipeline), root_url)
        return unless blueprint

        create!(blueprint_project: blueprint, deployed_project: pipeline.project,
          finished_at: pipeline.finished_at || Time.current)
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
    end
  end
end
