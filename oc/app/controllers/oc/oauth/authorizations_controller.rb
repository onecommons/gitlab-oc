# frozen_string_literal: true

module OC
  module Oauth
    module AuthorizationsController
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      prepended do
        # Before the action, so that neither a trusted application nor a
        # remembered consent skips it.
        before_action :oc_enforce_wallet_rules, :oc_enforce_access_policy, :oc_enforce_pairwise_rules,
          :oc_enforce_wallet_account_rules, only: [:new, :create]
      end

      private

      # @note An answer to max_age has to include auth_time, which is the same for every
      #   application the user signs in to, so two of them could match users by it.
      override :handle_oidc_max_age_param!
      def handle_oidc_max_age_param!(owner)
        if owner && params[:max_age].present? && pre_auth.client.application.oc_pairwise? # rubocop:disable Rails/StrongParams -- as in the gem
          raise ::Doorkeeper::OpenidConnect::Errors::InvalidRequest
        end

        super
      end

      # @note Without the page, one application can send a returning user on to another
      #   with their ID in the request, and the two can match them unnoticed.
      override :reauthorize_without_consent?
      def reauthorize_without_consent?
        super && !pre_auth.client.application.oc_pairwise?
      end

      # @note For prompt=none, which otherwise passes on any earlier consent
      override :oidc_consent_required?
      def oidc_consent_required?(owner)
        super || pre_auth.client.application.oc_pairwise?
      end

      # @note The rules for private IDs and wallets explain it better, and let the user resend the email
      override :verify_confirmed_email!
      def verify_confirmed_email!
        return super unless pre_auth.authorizable?

        super unless pre_auth.client.application.oc_pairwise? || oc_wallet?
      end

      def oc_wallet?
        ::OC::Gitlab::Auth::OAuth::Wallet.application?(pre_auth.client.application)
      end

      # @note The wallet runs on the user's computer, where another program could catch the code.
      #   Doorkeeper asks for the verifier only if there is a challenge, and accepts 'plain'.
      def oc_enforce_wallet_rules
        return unless pre_auth.authorizable?

        return unless oc_wallet?

        if !::OC::Gitlab::Auth::OAuth::Wallet.usable?(pre_auth.client.application)
          pre_auth.error = :unauthorized_client
        elsif pre_auth.code_challenge.blank? || pre_auth.code_challenge_method != 'S256'
          pre_auth.error = :invalid_code_challenge_method
        end

        render 'doorkeeper/authorizations/error', status: :bad_request if pre_auth.error
      end

      # @note Never redirects by itself. The link answers what "Deny" on the consent page
      #   does, so the application can't tell that the user was refused.
      def oc_enforce_pairwise_rules
        return unless pre_auth.authorizable? && pre_auth.client.application.oc_pairwise?

        rules = ::OC::Gitlab::Auth::OAuth::PairwiseSignIn.new(current_user)
        refusal = rules.refusal
        return unless refusal

        render 'doorkeeper/authorizations/oc_pairwise_refused', locals: {
          application_name: pre_auth.client.name, redirect_uri: authorization.deny.redirect_uri,
          refusal: refusal, allowed_from: rules.allowed_from, minimum_age: rules.minimum_age
        }
      end

      # @note Only explains. The endpoint for credentials checks the same rules at each request.
      def oc_enforce_wallet_account_rules
        return unless pre_auth.authorizable? && oc_wallet?

        @oc_wallet_connection = ::OC::Authn::WalletConnection.new(current_user)
        rules = ::OC::Gitlab::Auth::OAuth::PairwiseSignIn.new(current_user)
        refusal = :impersonation if session[:impersonator_id].present?
        refusal ||= rules.refusal || (:old_wallet if @oc_wallet_connection.blocked?)
        return unless refusal

        render 'doorkeeper/authorizations/oc_wallet_refused', locals: {
          redirect_uri: authorization.deny.redirect_uri, refusal: refusal, rules: rules
        }
      end

      def oc_enforce_access_policy
        return unless pre_auth.authorizable?
        return if ::OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(pre_auth.client.application, current_user)

        denial = authorization.deny
        return redirect_or_render(denial) if oc_consent_known? || !denial.redirectable?

        # Users who meet the rules stop at the consent page. Sending the others straight
        # back would tell any site that links here which of the two a visitor is.
        render 'doorkeeper/authorizations/oc_denied',
          locals: { application_name: pre_auth.client.name, redirect_uri: denial.redirect_uri }
      end

      def oc_consent_known?
        application = pre_auth.client.application

        application.trusted? || ::OauthAccessToken.authorized_tokens_for(application.id, current_user).exists?
      end
    end
  end
end
