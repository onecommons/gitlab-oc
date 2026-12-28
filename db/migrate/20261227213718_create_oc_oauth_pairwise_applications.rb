# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCOauthPairwiseApplications < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def up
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

  # @note Without its row an application gets the users' real IDs, and the private ones are lost.
  def down
    # A migration that changes the schema can't read data otherwise, or this table on the ci and sec connections
    in_use = Gitlab::Database::QueryAnalyzers::RestrictAllowedSchemas.with_suppressed do
      Gitlab::Database::QueryAnalyzers::GitlabSchemasValidateConnection.with_suppressed do
        select_value('SELECT 1 FROM oc_oauth_pairwise_applications LIMIT 1')
      end
    end
    raise 'Delete the OAuth applications with private user IDs before you roll back' if in_use

    drop_table :oc_oauth_pairwise_applications
  end
end
