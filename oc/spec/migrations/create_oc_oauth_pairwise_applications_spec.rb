# frozen_string_literal: true

require 'spec_helper'
require_migration!

RSpec.describe CreateOCOauthPairwiseApplications, :migration, feature_category: :system_access do
  let(:pairwise_applications) { table(:oc_oauth_pairwise_applications) }

  def table_exists?
    ApplicationRecord.connection.table_exists?(:oc_oauth_pairwise_applications)
  end

  it 'rolls back when there are no applications with private user IDs', :aggregate_failures do
    schema_migrate_up!
    expect(table_exists?).to be(true)

    schema_migrate_down!
    expect(table_exists?).to be(false)
  end

  %i[gitlab_ci gitlab_sec].each do |schema|
    it "rolls back on the #{schema} connection", migration: schema do
      schema_migrate_up!

      expect { schema_migrate_down! }.not_to raise_error
    end
  end

  it 'does not roll back while there are any', :aggregate_failures do
    schema_migrate_up!
    organization = table(:organizations).create!(name: 'Example', path: 'example')
    application = table(:oauth_applications).create!(name: 'Example', uid: 'uid', secret: 'secret',
      redirect_uri: 'https://example.com', organization_id: organization.id)
    pairwise_applications.create!(oauth_application_id: application.id, organization_id: organization.id,
      sector: SecureRandom.uuid, secret: '{}')

    expect { schema_migrate_down! }.to raise_error(/Delete the OAuth applications/)
    expect(pairwise_applications.count).to eq(1)
  ensure
    pairwise_applications.delete_all
  end
end
