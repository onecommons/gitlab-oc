# frozen_string_literal: true

class AddSectorApplicationsCountToOCOauthPairwiseApplications < Gitlab::Database::Migration[2.4]
  milestone '19.7'

  def up
    add_column :oc_oauth_pairwise_applications, :sector_applications_count, :integer, default: 1, null: false
  end

  def down
    if select_value('SELECT 1 FROM oc_oauth_pairwise_applications LIMIT 1')
      raise 'Delete the OAuth applications with private user IDs before you roll back'
    end

    remove_column :oc_oauth_pairwise_applications, :sector_applications_count
  end
end
