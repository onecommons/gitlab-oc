# frozen_string_literal: true

module OC
  module NotificationService
    extend ::Gitlab::Utils::Override

    # Unfurl's git tokens are minted and renewed by the integration rather than
    # requested by anyone, so a notice on every renewal is noise.
    UNFURL_TOKEN_NAMES = [::OC::GIT_TOKEN_NAME, ::OC::CLOUDMAP_PUSH_TOKEN_NAME].freeze

    override :access_token_created
    def access_token_created(user, token_name)
      super unless UNFURL_TOKEN_NAMES.include?(token_name)
    end

    override :access_token_rotated
    def access_token_rotated(user, token_name)
      super unless UNFURL_TOKEN_NAMES.include?(token_name)
    end

    def oc_wallet_connected(enrollment)
      mailer.oc_wallet_connected_email(enrollment).deliver_later
    end

    def oc_wallet_signed_in_again(enrollment, time)
      mailer.oc_wallet_signed_in_again_email(enrollment, time).deliver_later
    end

    def oc_wallet_disconnected(enrollment, time)
      mailer.oc_wallet_disconnected_email(enrollment, time).deliver_later
    end

    def oc_wallet_ended(enrollment)
      mailer.oc_wallet_ended_email(enrollment).deliver_later
    end

    def oc_wallet_link_requested(user, token)
      mailer.oc_wallet_link_email(user, token).deliver_later
    end
  end
end
