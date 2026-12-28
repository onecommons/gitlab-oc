# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCMachineEnvironments < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    create_table :oc_machine_environments do |t|
      t.references :project, null: false, index: false, foreign_key: { on_delete: :cascade }

      t.timestamps_with_timezone null: false
      t.datetime_with_timezone :enrollment_token_expires_at
      t.datetime_with_timezone :enrolled_at

      t.text :name, null: false, limit: 255
      t.text :version, null: false, limit: 255
      t.text :enrollment_token_encrypted, limit: 255,
        index: { unique: true, name: 'index_oc_machine_environments_on_enrollment_token_encrypted' }
      t.text :credential_digest, limit: 255,
        index: { unique: true, name: 'index_oc_machine_environments_on_credential_digest' }
      # Encrypted (`encrypts :content`), so larger than the 256 KiB that the model allows
      t.text :content, null: false, limit: 512.kilobytes

      t.index [:project_id, :name], unique: true, name: 'index_oc_machine_environments_on_project_id_and_name'
    end
  end
end
