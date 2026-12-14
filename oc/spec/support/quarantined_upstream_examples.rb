# frozen_string_literal: true

# Upstream examples that fail intermittently in the fork's CI and test nothing
# the fork changed. They run only because the fork edits elsewhere in their
# file. Tagged :quarantine, which spec.yml's --tag ~quarantine leaves out and
# upstream's hook skips under CI; they still run locally. Matched on the full
# description, so one an upgrade renames runs again instead of the entry
# landing on another example.
OC_QUARANTINED_UPSTREAM_EXAMPLES = {
  'spec/requests/api/projects_spec.rb' => {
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
