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
