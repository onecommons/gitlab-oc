# frozen_string_literal: true

module OC
  module Projects
    # OC Change -- keeps OC::Projects::ExploreBlueprintsCache filled.
    class RefreshExploreBlueprintsCacheWorker
      include ApplicationWorker
      include CronjobQueue # rubocop:disable Scalability/CronWorkerContext -- runs as no user, for no project

      data_consistency :sticky
      feature_category :groups_and_projects
      idempotent!

      def perform
        log_extra_metadata_on_done(:refreshed, ::OC::Projects::ExploreBlueprintsCache.refresh)
      end
    end
  end
end
