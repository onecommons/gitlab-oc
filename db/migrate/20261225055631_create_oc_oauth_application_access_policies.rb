# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCOauthApplicationAccessPolicies < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    create_table :oc_oauth_application_access_policies do |t|
      # rubocop:disable Migration/ForeignKeysToDestroyServiceTables -- see destroy_service_foreign_keys_todo.yml
      t.references :oauth_application, null: false,
        index: { unique: true, name: 'index_oc_oauth_app_access_policies_on_oauth_application_id' },
        foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      t.references :organization, null: false,
        index: { name: 'index_oc_oauth_app_access_policies_on_organization_id' },
        foreign_key: { to_table: :organizations, on_delete: :cascade }
      # rubocop:enable Migration/ForeignKeysToDestroyServiceTables

      t.timestamps_with_timezone null: false

      t.integer :access_token_ttl
      t.jsonb :rules, null: false, default: {}
    end
  end
end
