# frozen_string_literal: true

module OC
  module Oauth
    module TokensController
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      OC_WALLET_GRANT_TYPES = %w[authorization_code refresh_token].freeze

      prepended do
        # Before the action, which uses up the code or refresh token
        before_action :oc_verify_wallet_key, only: [:create] # rubocop:disable Rails/LexicallyScopedActionFilter -- upstream's action
        after_action :oc_report_wallet_sign_in, only: [:create] # rubocop:disable Rails/LexicallyScopedActionFilter -- upstream's action
      end

      private

      def oc_verify_wallet_key
        applications = [server.client&.application, exchanged_grant_or_token&.application]
        wallet = applications.find { |application| ::OC::Gitlab::Auth::OAuth::Wallet.application?(application) }
        return unless wallet
        return oc_render_wallet_error('unauthorized_client') unless oc_wallet_request_allowed?(wallet)

        url = ::Gitlab::Utils.append_path(::Gitlab.config.gitlab.url, '/oauth/token')
        thumbprint = ::OC::Gitlab::Auth::OAuth::DpopProof.new(request, url: url).verify
        return oc_render_wallet_error('invalid_dpop_proof') unless thumbprint

        strategy.request.oc_dpop_thumbprint = thumbprint
        @oc_wallet_request = true
      end

      # @note Here and not at the first credential, because a thief could refresh the token before that
      def oc_report_wallet_sign_in
        return unless @oc_wallet_request && response.successful?
        return unless params.permit(:grant_type)[:grant_type] == 'authorization_code'

        connection = ::OC::Authn::WalletConnection.new(::User.find(authorize_response.token.resource_owner_id))
        return unless connection.active? && connection.last_day

        ::NotificationService.new.oc_wallet_signed_in_again(connection.enrollment, Time.current)
      end

      def oc_wallet_request_allowed?(application)
        ::OC::Gitlab::Auth::OAuth::Wallet.usable?(application) &&
          OC_WALLET_GRANT_TYPES.include?(params.permit(:grant_type)[:grant_type])
      end

      def oc_render_wallet_error(error)
        response.headers['Cache-Control'] = 'no-store'
        render json: { error: error }, status: :bad_request
      end

      # @note Upstream's answer says what state the user's organization is in
      override :render_organization_maintenance_mode_error
      def render_organization_maintenance_mode_error(organization)
        return super unless exchanged_grant_or_token.application&.oc_pairwise?

        render json: { error: 'temporarily_unavailable', error_description: _('Try again later.') },
          status: :service_unavailable
      end
    end
  end
end
