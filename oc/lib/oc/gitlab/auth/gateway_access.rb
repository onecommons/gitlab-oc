# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      # Evaluates the access rules of an API definition for a request to the
      # gateway. Unlike signing in to an application, a request may come from a
      # guest, may be a write, and instance admins reach every project and group.
      class GatewayAccess < OAuth::AccessPolicy
        PUBLIC = 'public'
        PRIVATE = 'private'

        READ_METHODS = %w[GET HEAD].freeze

        # @note A rule is one level for every method, or { read:, write: }
        def self.level_for(method, rule)
          return rule unless rule.is_a?(Hash)

          rule[READ_METHODS.include?(method) ? 'read' : 'write']
        end

        def initialize(rules, user, method:, admins_pass: true)
          super(rules, user)

          @method = method
          @admins_pass = admins_pass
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

        def guest_passes?
          level('auth_project_access') == 'public' && project.present? &&
            ::Ability.allowed?(nil, :read_project, project)
        end

        def project_access
          admin_passes? ? ::Gitlab::Access::OWNER : super
        end

        def group_access
          admin_passes? ? ::Gitlab::Access::OWNER : super
        end

        # @note The account flag, because admin mode exists only in a browser session.
        def admin_passes?
          @admins_pass && user.admin? # rubocop:disable Cop/UserAdmin -- see the note
        end
      end
    end
  end
end
