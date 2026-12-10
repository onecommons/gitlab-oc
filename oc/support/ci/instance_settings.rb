# frozen_string_literal: true

# How a GDK and the CI image are configured, as a rails runner script:
#
#   bin/rails runner oc/support/ci/instance_settings.rb
#
# The application settings every Unfurl Cloud instance gets, then the instance
# CI variables development and CI need. Production sets its own variables from
# its blueprint; the "Instance settings" section of .ai/oc.md explains each.
require_relative '../instance_settings'

admin = User.admins.first # not User.first: lowest id is not necessarily an admin

# Unused since UNFURL_CLOUDMAP_JSON was retired; kept for the next variable
# that needs the server's absolute URL.
# unfurl_server_url =
#   ::OC::Repositories::UnfurlServer.browser_url ||
#   abort('Neither UNFURL_SERVER_URL nor extra.unfurl_server_url is set; ' \
#     'a URL built from it would be a relative path the browser resolves against GitLab.')

# 'cypress-e2e' is what the fork's cypress suite signs up with (OC_INVITE_CODE,
# with OC_USERNAME/OC_PASSWORD unset so it takes the signup path, which is the
# only one that creates a dashboard). Never on a production instance: the
# second approves anyone who signs up with that code.
instance_vars = {
  'UNFURL_VALID_INVITE_CODES' => 'cypress-e2e',
  'UNFURL_APPROVE_MATCHING_CODES' => '\Acypress-e2e\z', # single-quoted: double quotes eat the backslashes
  # The e2e suite's deploys are dry runs, which otherwise count as nothing.
  # Development and CI only: unfurl.cloud never sets it.
  'OC_COUNT_DRY_RUN_DEPLOYMENTS' => 'true'
}

# For deploy jobs, so unprotected: in this fork a protected instance variable
# reaches no job. The Unfurl server's rules (oc/scripts/unfurl.rb), so jobs
# fetch onecommons packages from this instance as the server does.
job_vars = {
  'UNFURL_PACKAGE_RULES' => [
    'gitlab.com/onecommons/*', 'unfurl.cloud/onecommons/*',
    'unfurl.cloud/onecommons/*', "#{::Gitlab.config.gitlab.url}/onecommons/*#main"
  ].join(' ')
}

# with_indifferent_access is not optional: the service looks the record up with
# attributes[:id] but strips it with except('id'), because it is written for
# ActionController::Parameters. A plain Hash misses the lookup and tries to
# create a duplicate key.
attributes = instance_vars.merge(job_vars).map do |key, value|
  { id: ::Ci::InstanceVariable.find_by(key: key)&.id,
    key: key, value: value, protected: !job_vars.key?(key), masked: false }.compact.with_indifferent_access
end

service = ::Ci::UpdateInstanceVariablesService.new({ variables_attributes: attributes }, admin)
raise service.errors.join(', ') unless service.execute
