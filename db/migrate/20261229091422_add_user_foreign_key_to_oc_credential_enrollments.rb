# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class AddUserForeignKeyToOCCredentialEnrollments < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  disable_ddl_transaction!

  def up
    # rubocop:disable Migration/ForeignKeysToDestroyServiceTables -- see destroy_service_foreign_keys_todo.yml
    add_concurrent_foreign_key :oc_credential_enrollments, :users, column: :user_id, on_delete: :nullify
    # rubocop:enable Migration/ForeignKeysToDestroyServiceTables
  end

  def down
    with_lock_retries do
      remove_foreign_key :oc_credential_enrollments, column: :user_id
    end
  end
end
