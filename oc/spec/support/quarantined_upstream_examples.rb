# frozen_string_literal: true

# Flaky upstream examples in files the fork edits elsewhere; spec.yml skips the
# :quarantine tag. Matched on the full description, so an example an upgrade
# renames runs again rather than the entry landing on another one.
OC_QUARANTINED_UPSTREAM_EXAMPLES = {
  'spec/requests/api/projects/sharing_spec.rb' => {
    'API::Projects POST /projects/:id/import_project_members/:project_id records the query' =>
      'Query count is off by one now and then; the fork does not touch member import'
  }
}.freeze

RSpec.configure do |config|
  OC_QUARANTINED_UPSTREAM_EXAMPLES.each do |file, examples|
    config.define_derived_metadata(file_path: %r{(\A|/)#{Regexp.escape(file)}\z}) do |metadata|
      reason = examples[metadata[:full_description]]
      metadata[:quarantine] = reason if reason
    end
  end
end
