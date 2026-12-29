# frozen_string_literal: true

module OC
  module Authn
    # Signs a user's wallet out. The enrollment stays, so the same wallet can connect again.
    class DisconnectWalletService
      # @note Looks at once whether a wallet is signed in, for callers that revoke tokens themselves
      def initialize(user)
        @user = user
        @connection = WalletConnection.new(user)
        @signed_in = connection.signed_in?
      end

      def execute
        return ServiceResponse.error(message: 'No wallet', reason: :not_found) unless signed_in

        revoke_tokens
        ::NotificationService.new.oc_wallet_disconnected(connection.enrollment, Time.current)

        ServiceResponse.success
      end

      # @note The second time for a token that a request made meanwhile from a code or refresh token
      def revoke_tokens
        current = ::OC::Gitlab::Auth::OAuth::Wallet.application

        2.times do
          [current&.id, *::OauthAccessToken.oc_wallet_application_ids(user)].compact.uniq.each do |id|
            ::Authn::OauthApplication.revoke_tokens_and_grants_for(id, user)
          end
        end
      end

      private

      attr_reader :user, :connection, :signed_in
    end
  end
end
