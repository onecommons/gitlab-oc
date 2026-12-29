# frozen_string_literal: true

module OC
  module OauthAccessToken
    extend ActiveSupport::Concern
    extend ::Gitlab::Utils::Override
    include ::Gitlab::Utils::StrongMemoize

    prepended do
      has_one :oc_dpop_binding, class_name: 'OC::Authn::OauthDpopBinding', inverse_of: :oauth_access_token
    end

    class_methods do
      extend ::Gitlab::Utils::Override

      override :iam_replicable_scope
      def iam_replicable_scope(relation)
        super.where('oauth_access_tokens.scopes IS DISTINCT FROM ?', ::OC::Gitlab::Auth::OAuth::Wallet::SCOPE)
      end

      # @note Only tokens of wallets have a key. Administrators can change the application,
      #   and back again, so the tokens may belong to an earlier one.
      def oc_wallet_application_ids(user)
        by_resource_owner(user).where(revoked_at: nil).where.associated(:oc_dpop_binding)
          .distinct.pluck(:application_id)
      end

      def oc_wallet_signed_in?(user)
        current = ::OC::Gitlab::Auth::OAuth::Wallet.application
        applications = [current&.id, *oc_wallet_application_ids(user)].compact

        by_resource_owner(user).where(revoked_at: nil, application_id: applications).exists?
      end
    end

    # @note The IAM service could use up a wallet's refresh token without asking for its key.
    #   Keep in sync with .iam_replicable_scope.
    override :iam_replication_needed?
    def iam_replication_needed?
      super && !oc_wallet_token?
    end

    # @note Only the credential endpoint takes a wallet's token, and it asks for the key. Its scope
    #   shows that without a query, because the wallet's application can have no other one.
    def oc_wallet_token?
      scopes.to_s == ::OC::Gitlab::Auth::OAuth::Wallet::SCOPE
    end

    override :token_type
    def token_type
      oc_wallet_token? && oc_dpop_binding ? 'DPoP' : super
    end

    # @note Nothing removes a token created while its application is being deleted
    override :accessible?
    def accessible?
      return false if oc_wallet_token?
      return false unless super
      return true unless oc_hides_user?

      oc_application_state == :pairwise && ::User.active.id_in(resource_owner_id).exists?
    end

    # @note Rendered by /oauth/token/info
    override :as_json
    def as_json(...)
      oc_hides_user? ? super.except(:resource_owner_id) : super
    end

    # @note Also true once the application is gone, because it may have been a pairwise one
    def oc_hides_user?
      oc_application_state != :ordinary
    end

    # @note Raises rather than let a pairwise application pass for an ordinary one
    def oc_pairwise_application
      return unless oc_hides_user?

      application&.oc_pairwise_application || raise(::OC::Authn::OauthPairwiseApplication::MissingError)
    end

    private

    # @note One query, so that a deletion can't fall between looking for the application
    #   and for its pairwise row. No state ever becomes :ordinary, so it can be kept.
    def oc_application_state
      return :ordinary if application_id.nil?

      id, pairwise_id = ::Authn::OauthApplication.where(id: application_id)
        .left_joins(:oc_pairwise_application)
        .pick(:id, ::OC::Authn::OauthPairwiseApplication.arel_table[:id])
      return :deleted if id.nil?

      pairwise_id ? :pairwise : :ordinary
    end
    strong_memoize_attr :oc_application_state
  end
end
