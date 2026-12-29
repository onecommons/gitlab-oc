# frozen_string_literal: true

module OC
  module Preview
    module NotifyPreview
      extend ActiveSupport::Concern

      def oc_wallet_connected_email
        oc_wallet_preview { |enrollment| ::Notify.oc_wallet_connected_email(enrollment).message }
      end

      def oc_wallet_signed_in_again_email
        oc_wallet_preview do |enrollment|
          ::Notify.oc_wallet_signed_in_again_email(enrollment, Time.current).message
        end
      end

      def oc_wallet_disconnected_email
        oc_wallet_preview { |enrollment| ::Notify.oc_wallet_disconnected_email(enrollment, Time.current).message }
      end

      def oc_wallet_ended_email
        oc_wallet_preview(state: :ending) { |enrollment| ::Notify.oc_wallet_ended_email(enrollment).message }
      end

      def oc_wallet_link_email
        ::Notify.oc_wallet_link_email(user, 'token').message
      end

      private

      def oc_wallet_preview(state: :active)
        cleanup do
          ::OC::Authn::CredentialEnrollment.for_user(user).delete_all
          yield ::OC::Authn::CredentialEnrollment.create!(user: user, organization_id: user.organization_id,
            state: state, latest_expires: Date.current.end_of_month)
        end
      end
    end
  end
end
