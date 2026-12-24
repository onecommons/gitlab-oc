# frozen_string_literal: true

# What every Unfurl Cloud instance is configured with, as a rails runner
# script. The production blueprint runs it from the image after each deploy:
#
#   gitlab-rails runner /srv/gitlab/oc/support/instance_settings.rb
#
# and oc/support/ci/instance_settings.rb runs it for a GDK and the CI image,
# then adds what only development and CI want. Instance CI variables, and
# anything else that differs per deployment (ci_job_live_trace_enabled, the
# root password), stay with whoever deploys. The "Instance settings" section
# of .ai/oc.md explains the settings, and which ones 19.3 removed.

# Removed in 19.3, do not re-add: in_product_marketing_emails_enabled and
# suggest_pipeline_enabled are gone from ApplicationSetting -- no attribute, no
# column -- and referencing either raises before anything after it applies.
admin = User.admins.first # not User.first: lowest id is not necessarily an admin

# Where / sends signed-out visitors: production's to the marketing site, any
# other instance's to its own sign-in page.
home_page_url = ::Gitlab.config.gitlab.host == 'unfurl.cloud' ? 'https://www.unfurl.cloud/' : ''

::ApplicationSettings::UpdateService
  .new(ApplicationSetting.current_without_cache, admin, { home_page_url: home_page_url })
  .execute

ApplicationSetting.current_without_cache.update!(
  # identity
  help_page_documentation_base_url: '', # serve oc/doc rather than docs.gitlab.com
  personal_access_token_prefix: 'uc-',

  # accounts
  user_default_external: true,
  require_admin_approval_after_user_signup: false,
  email_confirmation_setting: 'hard',
  invisible_captcha_enabled: true,

  # GitLab's own marketing, out of the UI
  hide_third_party_offers: true,
  whats_new_variant: 'disabled',
  help_page_hide_commercial_content: true,     # the DevSecOps pitch and promo links on /help
  version_check_enabled: false,                # the version badge only -- see .ai/oc.md
  duo_features_enabled: false,                 # AI promotion throughout the UI
  user_deactivation_emails_enabled: false,

  # telemetry: stop reporting to version.gitlab.com
  usage_ping_enabled: false,
  usage_ping_generation_enabled: false,        # both, or the worker still runs -- see .ai/oc.md
  include_optional_metrics_in_service_ping: false,
  gitlab_product_usage_data_enabled: false,    # jsonb accessor on service_ping_settings

  # Otherwise GitLab serves the Web IDE's VS Code assets from its own origin
  # whenever a browser can't reach the extension host domain.
  vscode_extension_marketplace_single_origin_fallback_enabled: false,

  # Every import source 19.3 offers. A GDK narrowed to a subset renders no
  # GitLab export button on /projects/new#import_project, which the
  # project-import e2e specs need. 19.3 dropped two that production had:
  # `gitlab` (the GitLab.com importer) and `phabricator`.
  import_sources: %w[github bitbucket bitbucket_server fogbugz git gitlab_project gitea manifest],

  # limits
  max_artifacts_size: 1024,

  # How a new project's default branch is protected. GitLab applies this jsonb,
  # not the vestigial default_branch_protection integer. Developers can push
  # and merge, so a Developer-role member's deployment can push its results,
  # but nobody can force-push to it.
  default_branch_protection_defaults: {
    allowed_to_push: [{ access_level: ::Gitlab::Access::DEVELOPER }],
    allowed_to_merge: [{ access_level: ::Gitlab::Access::DEVELOPER }],
    allow_force_push: false,
    developer_can_initial_push: false,
    code_owner_approval_required: false
  }
)
