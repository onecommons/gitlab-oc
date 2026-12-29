# frozen_string_literal: true

module OC
  module Authn
    # Ends the wallet of a user who lost it. A worker then tells the signing service.
    class EndWalletService
      # @note Takes the enrollment and not the user, or a late request could end the next wallet
      def initialize(enrollment)
        @enrollment = enrollment
        @user = enrollment.user
      end

      # @note One transaction, or a copy of the old wallet could go on renewing, and take the new
      #   enrollment before the user's new wallet does
      def execute
        done = CredentialEnrollment.transaction do
          ended = CredentialEnrollment.active.id_in(enrollment)
            .update_all(state: :ending, updated_at: Time.current) == 1
          DisconnectWalletService.new(user).revoke_tokens if ended

          ended
        end

        return ServiceResponse.error(message: 'No wallet', reason: :not_found) unless done

        # At once, and not when the signing service has answered: the user may not have done this
        ::NotificationService.new.oc_wallet_ended(enrollment)

        ServiceResponse.success
      end

      private

      attr_reader :enrollment, :user
    end
  end
end
