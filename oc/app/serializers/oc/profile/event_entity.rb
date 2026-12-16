# frozen_string_literal: true

module OC
  module Profile
    # OC Change -- names a deployment's blueprint for the Vue activity lists, but
    # not as the target, whose url is the dashboard, and only to a viewer who can
    # read the blueprint: seeing the dashboard says nothing about it.
    module EventEntity
      extend ActiveSupport::Concern

      prepended do
        expose :oc_blueprint, if: ->(event) { oc_readable_blueprint(event) } do |event|
          blueprint = oc_readable_blueprint(event)
          { full_name: blueprint.full_name, web_path: ::Gitlab::Routing.url_helpers.project_path(blueprint) }
        end
      end

      private

      def oc_readable_blueprint(event)
        return unless event.oc_blueprint_deployment? && event.visible_to_user?(current_user)

        blueprint = event.target&.blueprint_project
        blueprint if blueprint && ::Ability.allowed?(current_user, :read_project, blueprint)
      end
    end
  end
end
