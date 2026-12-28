# frozen_string_literal: true

class AddSectorApplicationsCountToOCOauthPairwiseApplications < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def up
    add_column :oc_oauth_pairwise_applications, :sector_applications_count, :integer, default: 1, null: false
  end

  def down
    # A migration that changes the schema can't read data otherwise, or this table on the ci and sec connections
    in_use = Gitlab::Database::QueryAnalyzers::RestrictAllowedSchemas.with_suppressed do
      Gitlab::Database::QueryAnalyzers::GitlabSchemasValidateConnection.with_suppressed do
        select_value('SELECT 1 FROM oc_oauth_pairwise_applications LIMIT 1')
      end
    end
    raise 'Delete the OAuth applications with private user IDs before you roll back' if in_use

    remove_column :oc_oauth_pairwise_applications, :sector_applications_count
  end
end
