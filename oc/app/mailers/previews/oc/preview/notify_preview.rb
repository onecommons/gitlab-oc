# frozen_string_literal: true

module OC
  module Preview
    module NotifyPreview
      extend ActiveSupport::Concern

      def oc_wallet_connected_email
        oc_wallet_preview { ::Notify.oc_wallet_connected_email(user).message }
      end

      def oc_wallet_disconnected_email
        oc_wallet_preview(state: :ending) { ::Notify.oc_wallet_disconnected_email(user).message }
      end

      def oc_wallet_link_email
        ::Notify.oc_wallet_link_email(user, 'token').message
      end

      private

      def oc_wallet_preview(state: :active)
        cleanup do
          ::OC::Authn::CredentialEnrollment.for_user(user).delete_all
          ::OC::Authn::CredentialEnrollment.create!(user: user, organization_id: user.organization_id, state: state,
            latest_expires: Date.current.end_of_month)

          yield
        end
      end
    end
  end
end
