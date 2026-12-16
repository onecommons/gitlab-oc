# frozen_string_literal: true

module OC
  # OC Change -- hides upstream's "Use GitLab locally" homepage widget, which
  # promotes GitLab's IDE extensions, GitLab Duo and the GitLab CLI.
  module HomepageData
    extend ::Gitlab::Utils::Override

    private

    override :homepage_app_data
    def homepage_app_data(user)
      super.merge(show_use_gitlab_locally_widget: 'false')
    end
  end
end
