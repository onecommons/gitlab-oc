# frozen_string_literal: true

module OC
  module Authn
    # After a new password: applications find out at their next refresh that the session is over
    class EndSignInsService
      def initialize(user)
        @user = user
      end

      def execute
        ::Authn::OauthApplication.oc_revoke_sign_ins_for(user)

        wallet = DisconnectWalletService.new(user)
        # Without a credential yet, there's nothing to disconnect, but maybe a token
        wallet.revoke_tokens if wallet.execute.error?

        ServiceResponse.success
      end

      private

      attr_reader :user
    end
  end
end
