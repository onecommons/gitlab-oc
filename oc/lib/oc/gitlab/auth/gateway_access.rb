# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      # Evaluates the access rules of an API definition for a request to the
      # gateway. Unlike signing in to an application, a request may come from a
      # guest and may be a write.
      class GatewayAccess < OAuth::AccessPolicy
        PUBLIC = 'public'
        PRIVATE = 'private'

        OTHER_RULES = %w[auth_access auth_group auth_group_access].freeze
        READ_METHODS = %w[GET HEAD].freeze

        # @note A rule is one level for every method, or { read:, write: }
        def self.level_for(method, rule)
          return rule unless rule.is_a?(Hash)

          rule[READ_METHODS.include?(method) ? 'read' : 'write']
        end

        def initialize(rules, user, method:, admin_account: true)
          super(rules, user)

          @method = method
          @admin_account = admin_account
        end

        # @note A shared cache may serve `public` responses to everyone, so it has to
        #   mean that a guest gets this answer, whoever is asking.
        def authtype
          return PUBLIC if rules.blank?
          return if user && !user.active?
          return PUBLIC if guest_passes?

          PRIVATE if allowed?
        end

        private

        def level(key)
          self.class.level_for(@method, rules[key])
        end

        # @note A public project meets only the project rule, and guests meet no other
        def guest_passes?
          return false if OTHER_RULES.any? { |key| rules.key?(key) }

          level('auth_project_access') == 'public' && project.present? &&
            ::Ability.allowed?(nil, :read_project, project)
        end

        # @note Without admin_account, no answer depends on whether the user is an admin
        def account_level
          return super if @admin_account

          ACCOUNT_LEVELS[user.external? ? 'external' : 'normal']
        end
      end
    end
  end
end
