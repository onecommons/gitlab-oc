# frozen_string_literal: true

module OC
  module Gitlab
    module ContributionsCalendar
      extend ::Gitlab::Utils::Override

      private

      override :collect_events_between
      def collect_events_between(start_time, end_time)
        super << oc_blueprint_deployment_events_between(start_time, end_time)
      end

      # No feature check: a deployment is as visible as its dashboard, and
      # contributed_project_ids already holds only what the viewer can see,
      # unless the contributor shows private contributions. Deleting a blueprint
      # removes its rows but not their events, which the feed then hides.
      # rubocop: disable CodeReuse/ActiveRecord -- mirrors project_events_created_between
      def oc_blueprint_deployment_events_between(start_time, end_time)
        contribution_events(start_time, end_time)
          .where(project_id: contributed_project_ids)
          .oc_for_blueprint_deployment
          .for_action(:created)
          .where(target_id: ::OC::Environments::BlueprintDeployment.select(:id))
      end
      # rubocop: enable CodeReuse/ActiveRecord
    end
  end
end
