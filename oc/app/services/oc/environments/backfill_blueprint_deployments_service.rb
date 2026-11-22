# frozen_string_literal: true

module OC
  module Environments
    # Records the deployments that finished before BlueprintDeployment rows were
    # kept: 15.11 counted them from pipeline variables on every request, so an
    # upgraded instance starts with an empty table. Safe to re-run.
    class BackfillBlueprintDeploymentsService
      BATCH_SIZE = 500

      def initialize(root_url = ::Gitlab.config.gitlab.url)
        @root_url = root_url
      end

      # The recorder's own test (BlueprintDeployment.deployment_of), so it reads
      # 15.11's rows and 18.9's artifacts alike and skips what the recorder
      # would. Rows only: the deployers of most past runs are not on record.
      def execute
        counts = Hash.new(0)

        ::Ci::Pipeline.success.each_batch(of: BATCH_SIZE) do |pipelines|
          rows = pipelines.filter_map { |pipeline| row_for(pipeline, counts) }
          next if rows.empty?

          inserted = BlueprintDeployment.insert_all(rows,
            unique_by: :index_oc_blueprint_deployments_on_deployed_project_and_time).length
          counts[:recorded] += inserted
          counts[:already_recorded] += rows.length - inserted
        end

        ServiceResponse.success(payload: counts)
      end

      private

      attr_reader :root_url

      def row_for(pipeline, counts)
        counts[:scanned] += 1
        return if BlueprintDeployment.blueprint_url(pipeline).blank?

        blueprint, _deployer = BlueprintDeployment.deployment_of(pipeline, root_url)
        unless blueprint
          counts[:skipped] += 1
          return
        end

        { blueprint_project_id: blueprint.id, deployed_project_id: pipeline.project_id,
          finished_at: pipeline.finished_at || pipeline.updated_at }
      end
    end
  end
end
