# frozen_string_literal: true

module OC
  module Authn
    # Ends the wallet of a user who lost it. A worker then tells the signing service.
    class DisconnectWalletService
      def initialize(user)
        @user = user
      end

      # @note One transaction, or a copy of the old wallet could go on renewing, and take the new
      #   enrollment before the user's new wallet does
      def execute
        disconnected = CredentialEnrollment.transaction do
          ended = CredentialEnrollment.active.for_user(user)
            .update_all(state: :ending, updated_at: Time.current) == 1
          revoke_tokens if ended

          ended
        end

        disconnected ? ServiceResponse.success : ServiceResponse.error(message: 'No wallet', reason: :not_found)
      end

      private

      attr_reader :user

      # @note The second time for a token that a request made meanwhile from a code or refresh token
      def revoke_tokens
        application = ::OC::Gitlab::Auth::OAuth::Wallet.application
        return unless application

        2.times { ::Authn::OauthApplication.revoke_tokens_and_grants_for(application.id, user) }
      end
    end
  end
end
