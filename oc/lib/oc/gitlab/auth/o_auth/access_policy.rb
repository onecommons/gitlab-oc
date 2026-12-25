# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # Evaluates access rules for a user. The rules have the format and the
        # meaning of the Tyk plugins' check.py and check.go; the cases all three
        # must agree on are in oc/spec/fixtures/oauth/access_cases.json.
        class AccessPolicy
          DEFAULT_LEVEL = 'owner'

          # `public` has already been tried as "can read the project" when it is
          # looked up here. FOSS leaves minimal access members out, so `minimal`
          # is met by guests.
          LEVELS = {
            'public' => ::Gitlab::Access::GUEST,
            'minimal' => ::Gitlab::Access::GUEST,
            'guest' => ::Gitlab::Access::GUEST,
            'reporter' => ::Gitlab::Access::REPORTER,
            'developer' => ::Gitlab::Access::DEVELOPER,
            'maintainer' => ::Gitlab::Access::MAINTAINER,
            'owner' => ::Gitlab::Access::OWNER
          }.freeze

          ACCOUNT_LEVELS = { 'external' => 10, 'normal' => 20, 'admin' => 30 }.freeze

          class << self
            def allowed?(application, user)
              policy = application&.oc_access_policy

              policy.nil? || policy.allows?(user)
            end

            def revoke!(application, user)
              return unless application && user

              ::Authn::OauthApplication.revoke_tokens_and_grants_for(application.id, user)
            end
          end

          def initialize(rules, user)
            @rules = rules
            @user = user
          end

          def allowed?
            return true if rules.blank?
            return false unless user&.active?
            return true if readable_project_suffices?

            [account_passes?, project_passes?, group_passes?].compact.all?
          end

          private

          attr_reader :rules, :user

          # @note Signing in is not a write, so { read:, write: } means its read level
          def level(key)
            value = rules[key]
            value.is_a?(Hash) ? value['read'] : value
          end

          def readable_project_suffices?
            return false unless level('auth_project_access') == 'public' && project

            # Not Ability: it lets an admin in admin mode, which exists only in a
            # browser session, read every project, so refreshes would then fail.
            project.public? || (project.internal? && !user.external?) ||
              project_access >= ::Gitlab::Access::GUEST
          end

          def account_passes?
            return unless rules.key?('auth_access')

            required = ACCOUNT_LEVELS[level('auth_access')]
            required.present? && account_level >= required
          end

          def account_level
            # Admin mode does not matter: the rule is about the account.
            return ACCOUNT_LEVELS['admin'] if user.admin? # rubocop:disable Cop/UserAdmin -- see above

            ACCOUNT_LEVELS[user.external? ? 'external' : 'normal']
          end

          def project_passes?
            return unless rules.key?('auth_project') || rules.key?('auth_project_access')

            meets?('auth_project_access') { project && project_access }
          end

          def group_passes?
            return unless rules.key?('auth_group') || rules.key?('auth_group_access')

            meets?('auth_group_access') { group && group_access }
          end

          def meets?(key)
            required = LEVELS[level(key) || DEFAULT_LEVEL]
            access = yield if required

            access.present? && access >= required
          end

          def project_access
            project.team.max_member_access_for_user(user, only_concrete_membership: true)
          end

          def group_access
            group.max_member_access_for_user(user, only_concrete_membership: true)
          end

          def project
            return @project if defined?(@project)

            @project = ::Project.without_deleted.find_by_id(rules['auth_project'])
          end

          def group
            return @group if defined?(@group)

            @group = ::Group.find_by_id(rules['auth_group'])
          end
        end
      end
    end
  end
end
