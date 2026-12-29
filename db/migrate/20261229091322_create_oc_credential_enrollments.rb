# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCCredentialEnrollments < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    create_table :oc_credential_enrollments do |t|
      # Its foreign key comes in the next migration, because users is busy
      t.bigint :user_id, index: { name: 'index_oc_credential_enrollments_on_user_id' }
      # No cascade: the signing service has to hear of the end first
      t.references :organization, null: false,
        index: { name: 'index_oc_credential_enrollments_on_organization_id' },
        foreign_key: { to_table: :organizations }

      t.timestamps_with_timezone null: false
      t.datetime_with_timezone :last_renewed_at

      t.date :latest_expires
      t.date :delete_after
      t.integer :state, limit: 2, null: false, default: 0
      t.boolean :replacement, null: false, default: false
      t.text :number, limit: 32, index: { unique: true, name: 'index_oc_credential_enrollments_on_number' }

      t.index :user_id, unique: true, where: 'state = 0', name: 'index_oc_credential_enrollments_on_active_user_id'
    end
  end
end
