# frozen_string_literal: true

module OC
  module Emails
    module Profile
      def oc_wallet_connected_email(user)
        oc_wallet_email(user, _('A wallet was connected to your %{brand} account')) if user&.active?
      end

      # @note Not only for active users: it's a warning if someone else did it
      def oc_wallet_disconnected_email(user)
        oc_wallet_email(user, _('The wallet of your %{brand} account was disconnected'))
      end

      # @note To the address of the account, because it confirms who the user is
      def oc_wallet_link_email(user, token)
        @user = user
        @target_url = oc_user_settings_lost_wallet_url(token: token)

        email_with_layout(to: user.email, subject: subject(_('Confirm that you lost your wallet')))
      end

      private

      def oc_wallet_email(user, title)
        @user = user
        @connection = ::OC::Authn::WalletConnection.new(user)
        @brand = ::OC.brand_title
        return unless @connection.enrollment

        email_with_layout(to: user.notification_email_or_default, subject: subject(format(title, brand: @brand)))
      end
    end
  end
end
