# frozen_string_literal: true

module OC
  module Emails
    module Profile
      def oc_wallet_connected_email(enrollment)
        return unless enrollment.user&.active?

        oc_wallet_email(enrollment, _('A wallet was connected to your %{brand} account'))
      end

      # @note Not only for active users, like the next two: they're warnings if someone else did it
      def oc_wallet_signed_in_again_email(enrollment, time)
        return unless enrollment.user

        @time = time
        oc_wallet_email(enrollment, _('A wallet signed in to your %{brand} account again'))
      end

      def oc_wallet_disconnected_email(enrollment, time)
        return unless enrollment.user

        @time = time
        oc_wallet_email(enrollment, _('The wallet of your %{brand} account was disconnected'))
      end

      # @note The user may have a new wallet by now
      def oc_wallet_ended_email(enrollment)
        return unless enrollment.user

        connection = ::OC::Authn::WalletConnection.new(enrollment.user)
        @next_start_on = connection.next_start_on unless connection.active?

        oc_wallet_email(enrollment, _('The connection to your %{brand} wallet was ended'))
      end

      # @note To the address of the account, because it confirms who the user is
      def oc_wallet_link_email(user, token)
        @user = user
        @target_url = oc_user_settings_lost_wallet_url(token: token)

        email_with_layout(to: user.email, subject: subject(_('Confirm that you lost your wallet')))
      end

      private

      def oc_wallet_email(enrollment, title)
        @enrollment = enrollment
        @user = enrollment.user

        email_with_layout(
          to: @user.notification_email_or_default,
          subject: subject(format(title, brand: ::OC.brand_title))
        )
      end
    end
  end
end
