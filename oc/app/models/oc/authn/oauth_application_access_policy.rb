# frozen_string_literal: true

module OC
  module Authn
    # Who may sign in to an OAuth application, and how long its access tokens last.
    class OauthApplicationAccessPolicy < ::ApplicationRecord
      self.table_name = 'oc_oauth_application_access_policies'

      RULE_KEYS = %w[auth_project auth_project_access auth_group auth_group_access auth_access].freeze
      SETTINGS = (RULE_KEYS + %w[access_token_ttl]).freeze

      # The bounds of the instance's own oauth_access_token_expires_in
      ACCESS_TOKEN_TTL_RANGE = 300..7200

      belongs_to :oauth_application, class_name: '::Authn::OauthApplication', inverse_of: :oc_access_policy
      belongs_to :organization, class_name: '::Organizations::Organization'

      scope :for_applications, ->(applications) { where(oauth_application_id: applications.select(:id)) }

      before_validation :copy_organization, :resolve_paths

      validates :access_token_ttl, allow_nil: true,
        numericality: { only_integer: true, in: ACCESS_TOKEN_TTL_RANGE }
      validate :targets_allowed
      validate :names_a_target
      validates :rules, if: -> { errors.empty? }, json_schema: {
        filename: 'oc_oauth_application_access_policy_rules',
        base_directory: %w[oc app validators json_schemas],
        detail_errors: true,
        size_limit: 4.kilobytes
      }

      after_commit :audit_change, on: [:create, :update]

      # @note Targets are paths or ids, as the settings form posts them
      def settings=(settings)
        settings = settings.to_h.stringify_keys.slice(*SETTINGS).transform_values { |value| strip(value) }.compact_blank

        self.access_token_ttl = settings.delete('access_token_ttl')

        # The form always posts a level, chosen or not
        %w[auth_project auth_group].each { |key| settings.delete("#{key}_access") unless settings.key?(key) }
        self.rules = settings
      end

      def allows?(user)
        return true if rules.blank?

        # Checked every time: a target can be transferred out of the owner's namespace.
        disallowed_targets.empty? && !targets_scheduled_for_deletion? &&
          ::OC::Gitlab::Auth::OAuth::AccessPolicy.new(rules, user).allowed?
      end

      %w[auth_project_access auth_group_access auth_access].each do |key|
        define_method(key) do
          level = rules[key].is_a?(Hash) ? rules[key]['read'] : rules[key]

          # The form has no option for minimal, and would select `public` instead
          level == 'minimal' ? 'guest' : level
        end
      end

      def auth_project
        target_path('auth_project')
      end

      def auth_group
        target_path('auth_group')
      end

      private

      def target_path(key)
        found = target(key)
        target_allowed?(found) ? found.full_path : rules[key]&.to_s
      end

      def strip(value)
        value.is_a?(String) ? value.strip : value
      end

      # @note Follows the application, which can be transferred
      def copy_organization
        self.organization_id = oauth_application.organization_id if oauth_application
      end

      # @note Ids, because the path of a renamed project can be taken by another one. What
      #   the application may not use stays as entered, so the form gives away no path or id.
      def resolve_paths
        resolved = rules.to_h { |key, value| [key, resolve(key, value)] }
        self.rules = resolved unless resolved == rules
      end

      def resolve(key, value)
        return value unless %w[auth_project auth_group].include?(key) && value.is_a?(String)

        by_id = value.match?(/\A\d+\z/)
        found = by_id ? target_class(key).find_by_id(value) : target_class(key).find_by_full_path(value)
        target_allowed?(found) ? found.id : value
      end

      def target_class(key)
        key == 'auth_project' ? ::Project : ::Group
      end

      def target(key)
        id = rules[key]
        target_class(key).find_by_id(id) if id.is_a?(Integer)
      end

      def disallowed_targets
        %w[auth_project auth_group].select { |key| rules.key?(key) && !target_allowed?(target(key)) }
      end

      def targets_scheduled_for_deletion?
        %w[auth_project auth_group].any? { |key| target(key)&.scheduled_for_deletion_in_hierarchy_chain? }
      end

      # @note Depends on where the target is, never on who wrote the rule: an author who
      #   lost access to a project would otherwise keep learning who its members are.
      def target_allowed?(target)
        return false unless target
        return true if instance_application?

        case oauth_application.owner
        when ::Group then namespace_of(target).traversal_ids.include?(oauth_application.owner_id)
        when ::User then target.is_a?(::Project) && target.namespace_id == oauth_application.owner.namespace&.id
        else false
        end
      end

      def namespace_of(target)
        target.is_a?(::Project) ? target.namespace : target
      end

      def instance_application?
        oauth_application.owner_id.nil?
      end

      # @note The same message whether or not the target exists, so that the form does
      #   not tell which private projects and groups do.
      def targets_allowed
        disallowed_targets.each do |key|
          errors.add(:base, target_messages[key])
        end
      end

      def target_messages
        {
          'auth_project' =>
            s_('OAuthApplication|The project was not found, or this application may not use it in its access rules.'),
          'auth_group' =>
            s_('OAuthApplication|The group was not found, or this application may not use it in its access rules.')
        }
      end

      # @note An account rule on its own would tell the application's owner who is an
      #   admin, external or blocked on the whole instance.
      def names_a_target
        return if rules.blank? || instance_application?
        return if rules.key?('auth_project') || rules.key?('auth_group')

        errors.add(:base, s_('OAuthApplication|Access rules must name a project or a group.'))
      end

      def audit_change
        changes = saved_changes.slice('rules', 'access_token_ttl')
        author = oauth_application.oc_access_policy_author
        return if changes.empty? || author.nil?

        ::Gitlab::Audit::Auditor.audit(
          name: 'oauth_application_updated',
          author: author,
          scope: oauth_application.owner || author,
          target: oauth_application,
          message: 'OAuth application access policy updated',
          additional_details: {
            application_name: oauth_application.name,
            application_id: oauth_application.id,
            changes: changes.to_h { |attribute, (from, to)| [attribute.to_sym, { from: from, to: to }] }
          }
        )
      end
    end
  end
end
