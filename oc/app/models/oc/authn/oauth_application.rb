# frozen_string_literal: true

module OC
  module Authn
    module OauthApplication
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      prepended do
        include PairwiseIds

        # Validated by oc_validate_access_policy, whose messages the settings form can show
        has_one :oc_access_policy, class_name: 'OC::Authn::OauthApplicationAccessPolicy',
          foreign_key: :oauth_application_id, inverse_of: :oauth_application, autosave: true, validate: false

        validate :oc_validate_access_policy

        attr_accessor :oc_access_policy_author
      end

      class_methods do
        def oc_delete_for_organization(organization)
          where(organization: organization).each_batch { |batch| batch.delete_all }
        end
      end

      def oc_access_policy_attributes=(attributes)
        return if oc_access_policy.nil? && attributes.to_h.except('auth_project_access', 'auth_group_access')
          .values.all?(&:blank?)

        (oc_access_policy || build_oc_access_policy).settings = attributes
      end

      # @note The IAM service issues tokens without asking Rails, so it cannot apply the rules
      #   or tie a token to the wallet's key, and its tokens hold the real user ID
      override :iam_routing_enabled?
      def iam_routing_enabled?
        super && !oc_pairwise? && (oc_access_policy.nil? || oc_access_policy.rules.blank?) &&
          !::OC::Gitlab::Auth::OAuth::Wallet.application?(self)
      end

      private

      # @note Only a changed policy: a rule whose project has since moved away must not
      #   keep the application from being renamed or its secret from being renewed.
      def oc_validate_access_policy
        return unless oc_access_policy&.changed?
        return if oc_access_policy.valid?

        oc_access_policy.errors.full_messages.each { |message| errors.add(:base, message) }
      end
    end
  end
end
