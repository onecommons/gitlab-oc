# frozen_string_literal: true

module OC
  module Authn
    # An OAuth application that learns only a private ID for each user. Design:
    # oc/doc/integration/oauth_pairwise_ids.md
    class OauthPairwiseApplication < ::ApplicationRecord
      self.table_name = 'oc_oauth_pairwise_applications'

      SCOPE = 'openid'
      SUBJECT_VERSION = 'oc-pairwise-v1'

      ID_TOKEN_CLAIMS = %i[iss sub aud exp iat nonce].freeze
      USERINFO_CLAIMS = %i[sub].freeze

      MissingSecretError = Class.new(StandardError)

      belongs_to :oauth_application, class_name: '::Authn::OauthApplication', inverse_of: :oc_pairwise_application
      belongs_to :organization, class_name: '::Organizations::Organization'

      encrypts :secret

      validates :sector, :secret, presence: true

      before_validation :copy_organization, :start_sector, on: :create

      # @note A nil owner means the applications of the instance
      def self.applications_of(owner)
        ::Authn::OauthApplication.where(owner: owner, id: select(:oauth_application_id)).order(:name, :id)
      end

      def self.choices_for(owner)
        applications_of(owner).limit(100).pluck(:name, :id)
      end

      def join_sector_of(other)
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

      private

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
