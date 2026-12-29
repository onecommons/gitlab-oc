# frozen_string_literal: true

module OC
  module ApplicationSetting
    extend ActiveSupport::Concern

    prepended do
      validates :oc_credentials_daily_limit,
        numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 1000 }
      validates :oc_credentials_yearly_replacements,
        numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
      validates :oc_credentials_service_url,
        addressable_url: ::ApplicationSetting::ADDRESSABLE_URL_VALIDATION_OPTIONS,
        allow_blank: true

      # Not when something else is saved: the application may have been deleted since
      validate :oc_validate_credentials, if: -> { oc_credentials_enabled && oc_credentials_changed? }
    end

    private

    # @note Their column holds other settings too
    def oc_credentials_changed?
      changed.any? { |name| name.start_with?('oc_credentials_') }
    end

    def oc_validate_credentials
      errors.add(:oc_credentials_service_url, :blank) if oc_credentials_service_url.blank?

      application = ::Authn::OauthApplication.by_uid(oc_credentials_application_uid.to_s)
      return if application && ::OC::Gitlab::Auth::OAuth::Wallet.suitable?(application)

      errors.add(:oc_credentials_application_uid,
        s_('AnonymousCredentials|must be the ID of an instance application that is not confidential or trusted, ' \
          'has no device authorization, and has only the cloud.unfurl.credential scope'))
    end
  end
end
