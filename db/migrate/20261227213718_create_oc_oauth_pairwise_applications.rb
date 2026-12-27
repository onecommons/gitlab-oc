# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCOauthPairwiseApplications < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    create_table :oc_oauth_pairwise_applications do |t|
      # rubocop:disable Migration/ForeignKeysToDestroyServiceTables -- see destroy_service_foreign_keys_todo.yml
      t.references :oauth_application, null: false,
        index: { unique: true, name: 'index_oc_oauth_pairwise_apps_on_oauth_application_id' },
        foreign_key: { to_table: :oauth_applications, on_delete: :cascade }
      # No cascade: an application that lost its row would release real user IDs.
      t.references :organization, null: false,
        index: { name: 'index_oc_oauth_pairwise_apps_on_organization_id' },
        foreign_key: { to_table: :organizations }
      # rubocop:enable Migration/ForeignKeysToDestroyServiceTables

      t.timestamps_with_timezone null: false

      t.uuid :sector, null: false, index: { name: 'index_oc_oauth_pairwise_apps_on_sector' }
      t.jsonb :secret, null: false
    end
  end
end
