# frozen_string_literal: true

module OC
  module Authn
    module OauthApplications
      module RevokeService
        extend ::Gitlab::Utils::Override

        # @note Like "Disconnect wallet" on the Wallet page, also for tokens of an earlier wallet application
        override :execute
        def execute
          return super unless oc_wallet?

          disconnect = DisconnectWalletService.new(current_user)
          super.tap { |result| disconnect.execute if result.success? }
        end

        private

        def oc_wallet?
          [
            ::OC::Gitlab::Auth::OAuth::Wallet.application&.id,
            *::OauthAccessToken.oc_wallet_application_ids(current_user)
          ].include?(application_id.to_i)
        end
      end
    end
  end
end
