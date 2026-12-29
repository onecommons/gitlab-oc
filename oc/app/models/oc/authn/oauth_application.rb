# frozen_string_literal: true

module OC
  module Authn
    module OauthApplication
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      # They only tell an application who the user is and what they have access to
      OC_SIGN_IN_SCOPES = [*%w[openid profile email read_user], ::OC::Gitlab::Auth::ACCESS_CHECK_SCOPE.to_s].freeze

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

        # @note Not the tokens of tools that use the API or Git. The second time for a token that
        #   a request made meanwhile from a refresh token.
        def oc_revoke_sign_ins_for(user)
          2.times do
            oc_application_ids_of(user).each do |id|
              revoke_tokens_and_grants_in_batches(id, user) do |relation|
                relation.where.not(scopes: '')
                  .where("string_to_array(scopes, ' ') <@ ARRAY[?]", OC_SIGN_IN_SCOPES)
              end
            end
          end
        end

        private

        def oc_application_ids_of(user)
          [::OauthAccessGrant, ::OauthAccessToken].flat_map do |model|
            model.by_resource_owner(user).where(revoked_at: nil).distinct.pluck(:application_id)
          end.compact.uniq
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
