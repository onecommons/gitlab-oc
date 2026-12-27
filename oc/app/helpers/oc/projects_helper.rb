# frozen_string_literal: true

module OC
  module ProjectsHelper
    # A blueprint with no avatar gets an Unfurl placeholder rather than GitLab's
    # identicon. Mirrors placeholderAvatarUrl in
    # oc/app/assets/javascripts/explore/blueprints/constants.js -- keep the two
    # in step, or a blueprint's tile and its overview show different artwork.
    PLACEHOLDER_AVATARS = [4, 1, 2, 3, 4, 5, 6, 1, 2, 3].freeze

    def oc_placeholder_avatar_path(project)
      index = PLACEHOLDER_AVATARS[project.id % PLACEHOLDER_AVATARS.size]

      "/-/oc/assets/images/uf-avatar-placeholder-#{index}.svg"
    end

    # @note An unused response is kept and could answer a later read, so this lists only
    #   what oc-pages always requests, spelled as in its vue_shared/client_utils.
    def oc_dashboard_startup_calls(project)
      return unless current_user && can?(current_user, :read_project, project)

      add_page_startup_api_call('/api/v4/user')
      add_page_startup_api_call('/api/v4/unfurl_access_token')
      add_page_startup_api_call(oc_project_api_path(project))
      oc_branches_startup_call(project)

      # rubocop:disable Gitlab/Authz/PermissionCheck -- what Projects::VariablesController#show checks
      return unless can?(current_user, :admin_build, project)

      # rubocop:enable Gitlab/Authz/PermissionCheck
      add_page_startup_api_call("/#{project.full_path}/-/variables")
    end

    # @note The path is the one oc-pages assumes, whatever OC::User#own_dashboard finds.
    def oc_overview_startup_calls(blueprint)
      return unless current_user

      dashboard_path = "#{current_user.username}/dashboard"
      route = params[:vueroute].to_s
      draft = route.start_with?("deployment-drafts/#{dashboard_path}/")
      return unless route.empty? || draft

      dashboard = ::Project.find_by_full_path(dashboard_path)
      return unless dashboard

      oc_dashboard_startup_calls(dashboard)
      oc_branches_startup_call(blueprint) if draft
    end

    private

    def oc_project_api_path(project)
      "/api/v4/projects/#{ERB::Util.url_encode(project.full_path)}"
    end

    def oc_branches_startup_call(project)
      return unless project.repository_exists? && can?(current_user, :read_code, project)

      add_page_startup_api_call("#{oc_project_api_path(project)}/repository/branches")
    end
  end
end
