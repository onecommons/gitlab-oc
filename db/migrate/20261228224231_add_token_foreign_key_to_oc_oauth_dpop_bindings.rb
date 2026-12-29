# frozen_string_literal: true

# OC is an acronym inflection, so the table name camelizes with it.
class AddTokenForeignKeyToOCOauthDpopBindings < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  disable_ddl_transaction!

  def up
    add_concurrent_foreign_key :oc_oauth_dpop_bindings, :oauth_access_tokens,
      column: :oauth_access_token_id, on_delete: :cascade
  end

  def down
    with_lock_retries do
      remove_foreign_key :oc_oauth_dpop_bindings, column: :oauth_access_token_id
    end
  end
end
