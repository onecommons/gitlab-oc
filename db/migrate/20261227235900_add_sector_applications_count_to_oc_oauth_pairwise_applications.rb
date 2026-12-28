# frozen_string_literal: true

class AddSectorApplicationsCountToOCOauthPairwiseApplications < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def change
    add_column :oc_oauth_pairwise_applications, :sector_applications_count, :integer, default: 1, null: false
  end
end
