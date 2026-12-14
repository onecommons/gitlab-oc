# frozen_string_literal: true

require 'spec_helper'

require_migration!

RSpec.describe CreateOCReplicatedWorkItems, migration: :gitlab_main, feature_category: :team_planning do
  let(:connection) { ApplicationRecord.connection }
  let(:old_version) { described_class::OLD_VERSION }
  let(:version) { '20260828115947' }

  def recorded?(version)
    connection.select_value("SELECT 1 FROM schema_migrations WHERE version = '#{version}'").present?
  end

  # A database that ran this migration as the old version, like production: it
  # has the table and records only the old version, so migrate! runs it again.
  def migrated_as_old_version
    migrate!
    connection.execute("DELETE FROM schema_migrations WHERE version = '#{version}'")
    connection.execute("INSERT INTO schema_migrations (version) VALUES ('#{old_version}') ON CONFLICT DO NOTHING")
  end

  after do
    connection.execute("DELETE FROM schema_migrations WHERE version = '#{old_version}'")
    connection.remove_column(:vulnerability_exports, :filters, if_exists: true)
  end

  it 'creates the table on a database that never had it' do
    expect { migrate! }.to change { connection.table_exists?(:oc_replicated_work_items) }.from(false).to(true)
  end

  it 'gives up the old version so upstream 19.4 can use it' do
    migrated_as_old_version

    expect { migrate! }.not_to change { connection.columns(:oc_replicated_work_items).map(&:name) }
    expect(recorded?(old_version)).to be(false)
  end

  it 'leaves the old version alone once upstream has used it' do
    migrated_as_old_version
    connection.add_column(:vulnerability_exports, :filters, :jsonb, default: {}, null: false)

    migrate!

    expect(recorded?(old_version)).to be(true)
  end
end
