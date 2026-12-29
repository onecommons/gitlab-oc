# frozen_string_literal: true

module OC
  module Gitlab
    module ApplicationRateLimiter
      module LabkitAdapter
        module SupportedRateLimits
          extend ActiveSupport::Concern

          class_methods do
            extend ::Gitlab::Utils::Override

            # @note Generous, because one token makes the checks of a whole gateway
            override :rule_definitions
            def rule_definitions
              super.merge(
                oc_credential: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_credentials_by_user',
                  characteristics: %i[user],
                  limit: -> { ::Gitlab::CurrentSettings.current_application_settings.oc_credentials_daily_limit },
                  period: 1.day,
                  action: :limit
                ),
                oc_credential_attempt: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_credential_attempts_by_user',
                  characteristics: %i[user],
                  limit: 30,
                  period: 1.hour,
                  action: :limit
                ),
                oc_credential_nonce: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_credential_nonces_by_ip',
                  characteristics: %i[ip],
                  limit: 120,
                  period: 1.minute,
                  action: :limit
                ),
                oc_wallet_link: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_wallet_links_by_user',
                  characteristics: %i[user],
                  limit: 5,
                  period: 1.hour,
                  action: :limit
                ),
                oc_access_check: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_access_checks_by_token',
                  characteristics: %i[token],
                  limit: 6000,
                  period: 1.minute,
                  action: :limit
                ),
                oc_machine_environment: ::Labkit::RateLimit::Rule.new(
                  name: 'limit_oc_machine_environments_by_token',
                  characteristics: %i[token],
                  limit: 30,
                  period: 1.minute,
                  action: :limit
                )
              )
            end
          end
        end
      end
    end
  end
end
