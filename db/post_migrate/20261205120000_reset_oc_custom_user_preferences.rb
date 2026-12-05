# frozen_string_literal: true

# The 15.11 fork stored its own preference values in numbers upstream has since
# given to other choices, so restored users saw the wiki on every project page.
# Cannot tell an old value from the same number chosen after the upgrade.
class ResetOCCustomUserPreferences < Gitlab::Database::Migration[2.3]
  milestone '19.3'
  restrict_gitlab_migration gitlab_schema: :gitlab_main
  disable_ddl_transaction!

  BATCH_SIZE = 1000

  # custom_oc, now wiki -> files, the default
  PROJECT_VIEW = { 3 => 2 }.freeze
  # oc_custom_page, now your_activity -> projects, which still opens the user's
  # dashboard project; the fork's your_activity, now member_projects -> your_activity.
  # In this order, so the second does not undo the first.
  DASHBOARD = [[10, 0], [11, 10]].freeze

  def up
    users = define_batchable_model(:users, connection: connection)

    users.each_batch(of: BATCH_SIZE) do |batch|
      PROJECT_VIEW.each { |from, to| batch.where(project_view: from).update_all(project_view: to) }
      DASHBOARD.each { |from, to| batch.where(dashboard: from).update_all(dashboard: to) }
    end
  end

  def down
    # Irreversible: the reset rows cannot be told from users who chose these values.
  end
end
