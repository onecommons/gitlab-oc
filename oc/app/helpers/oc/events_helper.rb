# frozen_string_literal: true

module OC
  module EventsHelper
    extend ::Gitlab::Utils::Override

    override :icon_for_event
    def icon_for_event(note, size: 24)
      return sprite_icon('deployments', size: size) if note == 'oc_deployed'

      super
    end

    # The Atom feed's fallback builds a URL from the target, which for a
    # deployment has no route of its own.
    override :event_feed_url
    def event_feed_url(event)
      return super unless event.oc_blueprint_deployment?

      project_url(event.project)
    end

    override :event_feed_title
    def event_feed_title(event)
      return super unless event.oc_blueprint_deployment?

      blueprint = event.target.blueprint_project
      blueprint_name =
        can?(current_user, :read_project, blueprint) ? blueprint.full_name : s_('UnfurlActivity|a blueprint')

      # Plain text: the Atom builder escapes it.
      format(s_('UnfurlActivity|%{author} deployed %{blueprint} at %{dashboard}'),
        author: event.author_name, blueprint: blueprint_name, dashboard: event.resource_parent_name)
    end
  end
end
