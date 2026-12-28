# frozen_string_literal: true

# An application without a policy lets everyone sign in, so deleting an
# organization must not take away the policy of an application that has left it.
class KeepOCOauthAccessPoliciesWhenOrganizationDeleted < Gitlab::Database::Migration[2.4]
  disable_ddl_transaction!
  milestone '19.7'

  TABLE = :oc_oauth_application_access_policies
  CASCADING = 'fk_rails_70809f4723'
  RESTRICTING = 'fk_oc_oauth_app_access_policies_organization_id'

  def up
    add_concurrent_foreign_key TABLE, :organizations, column: :organization_id, on_delete: nil, name: RESTRICTING

    with_lock_retries { remove_foreign_key_if_exists TABLE, name: CASCADING }
  end

  def down
    add_concurrent_foreign_key TABLE, :organizations, column: :organization_id, on_delete: :cascade, name: CASCADING

    with_lock_retries { remove_foreign_key_if_exists TABLE, name: RESTRICTING }
  end
end
