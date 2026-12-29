# frozen_string_literal: true

module OC
  module UserSettings
    class WalletsController < ::ApplicationController
      layout 'profile'

      feature_category :system_access

      before_action :set_connection
      before_action :check_available
      before_action :require_wallet, except: :show

      def show; end

      # @note Only shows the page, because some mail programs open links to check them
      def lost
        @password_required = password_required?
        @token = lost_params[:token]
        @confirmed_by_link = valid_link?

        flash.now[:alert] = expired_link_message if @token.present? && !@confirmed_by_link
      end

      def send_link
        if ::Gitlab::ApplicationRateLimiter.throttled?(:oc_wallet_link, scope: { user: current_user })
          return redirect_to oc_user_settings_lost_wallet_path,
            alert: s_('AnonymousCredentials|You asked for too many links. Try again in an hour.')
        end

        ::NotificationService.new
          .oc_wallet_link_requested(current_user, @connection.enrollment.generate_token_for(:disconnection))

        redirect_to oc_user_settings_lost_wallet_path,
          notice: s_('AnonymousCredentials|We sent you an email with a link. It works once, for 30 minutes.')
      end

      def disconnect
        ::OC::Authn::DisconnectWalletService.new(current_user).execute

        redirect_to oc_user_settings_wallet_path, status: :found,
          notice: s_('AnonymousCredentials|Your wallet was disconnected.')
      end

      def end_connection
        return refuse unless link_given? ? valid_link? : valid_password?

        ::OC::Authn::EndWalletService.new(@connection.enrollment).execute

        redirect_to oc_user_settings_wallet_path,
          notice: s_('AnonymousCredentials|The connection to your lost wallet was ended.')
      end

      private

      # @note A wallet can also get lost while credentials are turned off
      def check_available
        render_404 unless @connection.enrollment || ::OC::Gitlab::Auth::OAuth::Wallet.enabled?
      end

      def set_connection
        @connection = ::OC::Authn::WalletConnection.new(current_user)
      end

      def require_wallet
        redirect_to oc_user_settings_wallet_path unless @connection.active?
      end

      def password_required?
        !current_user.password_automatically_set? && current_user.allow_password_authentication_for_web?
      end

      def link_given?
        lost_params[:token].present? || !password_required?
      end

      def valid_password?
        return true if current_user.valid_password?(lost_params[:current_password].to_s)

        current_user.increment_failed_attempts!
        false
      end

      # @note Only for the wallet that was connected when the link was sent
      def valid_link?
        ::OC::Authn::CredentialEnrollment
          .find_by_token_for(:disconnection, lost_params[:token]) == @connection.enrollment
      end

      def refuse
        message = link_given? ? expired_link_message : _('You must provide a valid current password.')

        redirect_to oc_user_settings_lost_wallet_path, alert: message
      end

      def expired_link_message
        s_('AnonymousCredentials|This link has expired, was already used, or belongs to another account.')
      end

      def lost_params
        params.permit(:token, :current_password)
      end
    end
  end
end
