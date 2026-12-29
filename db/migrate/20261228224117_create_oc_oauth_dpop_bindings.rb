# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class CreateOCOauthDpopBindings < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    create_table :oc_oauth_dpop_bindings do |t|
      # Its foreign key comes in the next migration, because oauth_access_tokens is busy
      t.bigint :oauth_access_token_id, null: false,
        index: { unique: true, name: 'index_oc_oauth_dpop_bindings_on_oauth_access_token_id' }
      t.references :organization, null: false,
        index: { name: 'index_oc_oauth_dpop_bindings_on_organization_id' },
        foreign_key: { on_delete: :cascade }

      t.timestamps_with_timezone null: false

      t.text :thumbprint, null: false, limit: 43
    end
  end
end
