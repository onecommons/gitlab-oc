# frozen_string_literal: true

module OC
  module Authn
    # An OAuth application that learns only a private ID for each user. Design:
    # oc/doc/integration/oauth_pairwise_ids.md
    class OauthPairwiseApplication < ::ApplicationRecord
      self.table_name = 'oc_oauth_pairwise_applications'

      SCOPE = 'openid'
      SUBJECT_VERSION = 'oc-pairwise-v1'

      MissingError = Class.new(StandardError)
      MissingSecretError = Class.new(StandardError)
      SectorGoneError = Class.new(StandardError)

      belongs_to :oauth_application, class_name: '::Authn::OauthApplication', inverse_of: :oc_pairwise_application
      belongs_to :organization, class_name: '::Organizations::Organization'

      encrypts :secret

      scope :for_applications, ->(applications) { where(oauth_application_id: applications.select(:id)) }

      validates :sector, :secret, presence: true

      before_validation :copy_organization, :start_sector, on: :create
      before_create :count_in_sector

      # @note A nil owner means the applications of the instance
      def self.applications_of(owner)
        ::Authn::OauthApplication.where(owner: owner, id: select(:oauth_application_id)).order(:name, :id)
      end

      def self.choices_for(owner)
        applications_of(owner).limit(100).pluck(:name, :id)
      end

      def join_sector_of(other)
        @joined_sector = other.sector
        self.sector = other.sector
        self.secret = other.secret
      end

      # @note Raises rather than fall back to an ID that reveals the user
      def subject_for(user)
        raise MissingSecretError, "No secret for OAuth application #{oauth_application_id}" if secret.blank?

        digest = OpenSSL::HMAC.digest('SHA256', secret, "#{SUBJECT_VERSION}:#{user.id}")
        Base64.urlsafe_encode64(digest, padding: false)
      end

      def names_sharing_ids
        applications_sharing_ids.map(&:name)
      end

      def applications_sharing_ids
        ::Authn::OauthApplication
          .where(id: self.class.where(sector: sector).where.not(id: id).select(:oauth_application_id))
          .order(:name, :id)
      end

      # @note The owner may have kept the IDs that a deleted application received
      def deleted_applications_count
        [sector_applications_count - applications_sharing_ids.count - 1, 0].max
      end

      private

      # @note Counts when an application joins, not when one is deleted: with the rows locked,
      #   deleting the other application at the same moment can't leave it uncounted.
      #   Raises rather than abort: a transaction around the save would swallow the rollback,
      #   and leave the application without this record, so with the users' real IDs.
      def count_in_sector
        return if @joined_sector.nil?

        others = self.class.where(sector: sector)
        counts = others.order(:id).lock.map(&:sector_applications_count)
        raise SectorGoneError, 'The application to share user IDs with was deleted' if counts.empty?

        self.sector_applications_count = counts.max + 1
        others.update_all(sector_applications_count: sector_applications_count)
      end

      def copy_organization
        self.organization_id ||= oauth_application&.organization_id
      end

      def start_sector
        return if sector.present?

        self.sector = SecureRandom.uuid
        self.secret = SecureRandom.hex(32)
      end
    end
  end
end
