# frozen_string_literal: true

module OC
  module API
    # Lets the API gateway ask whether a user, or a guest, meets the access rules
    # of an API definition. See oc/doc/integration/gateway_access_check.md
    class AccessCheck < ::API::Base
      include ::API::APIGuard

      RULES = %w[auth_access auth_project auth_project_access auth_group auth_group_access].freeze
      SIDES = %w[read write].freeze
      ADMIN_SCOPES = %i[api read_api].freeze
      USER_HEADER = 'HTTP_X_UNFURL_CHECK_USER'
      ID_TOKEN_HEADER = 'HTTP_X_UNFURL_ID_TOKEN'

      feature_category :system_access

      allow_access_with_scope [:read_user, ::OC::Gitlab::Auth::ACCESS_CHECK_SCOPE]

      helpers do
        def gateway_token?
          return false unless current_user && access_token
          return false unless access_token.scopes.map(&:to_sym).include?(::OC::Gitlab::Auth::ACCESS_CHECK_SCOPE)

          # Which user a check is about depends on this, so a token that merely
          # carries the scope must not pass for its owner's own credential.
          unless access_token.is_a?(::PersonalAccessToken) && current_user.project_bot? && current_user.bot_namespace
            forbidden!('Only project and group access tokens can use the oc_access_check scope')
          end

          true
        end

        def delegated?
          env.key?(USER_HEADER)
        end

        def checked_user
          return current_user unless gateway_token?
          return unless delegated?

          ::User.find_by_id(env[USER_HEADER])
        end

        def validate_headers!
          bad_request!('X-Unfurl-Id-Token is not supported') if env.key?(ID_TOKEN_HEADER)
          return unless delegated?

          # Never fall back to a guest check
          bad_request!('X-Unfurl-Check-User must be a user ID') unless env[USER_HEADER].match?(/\A[1-9]\d{0,17}\z/)
          forbidden!('X-Unfurl-Check-User needs a token with the oc_access_check scope') unless gateway_token?
        end

        def rules
          @rules ||= params.to_h.select { |key, _| key.start_with?('auth_') }.each do |key, value|
            # A rule that is ignored would let everyone in
            bad_request!("#{key} is not an access rule") unless RULES.include?(key)
            bad_request!("#{key} is invalid") unless valid_rule?(value)
          end
        end

        def valid_rule?(value)
          levels = value.is_a?(Hash) ? value.values : [value]

          levels.present? && levels.all? { |level| level.is_a?(String) && level.present? } &&
            (!value.is_a?(Hash) || (value.keys - SIDES).empty?)
        end

        def target(key)
          value = ::OC::Gitlab::Auth::GatewayAccess.level_for(params[:method], rules[key])
          return unless value

          key == 'auth_project' ? find_project(value) : find_group(value)
        end

        def targets
          @targets ||= rules.slice('auth_project', 'auth_group').to_h { |key, _| [key, target(key)] }
        end

        def authorize_targets!
          return if targets.any? && targets.values.all? { |found| found && token_covers?(found) }

          # The same answer for all of these, or it would tell which ones exist
          forbidden!('The rules must name a project or group that the token can read in its own group or project')
        end

        # @note Anyone can add a user to their own project and ask about them, so with
        #   a gateway token no answer may depend on who is an instance admin.
        def refuse_admin_rule!
          level = ::OC::Gitlab::Auth::GatewayAccess.level_for(params[:method], rules['auth_access'])
          forbidden!('A check that names a user cannot use the admin account rule') if level == 'admin'
        end

        def token_covers?(found)
          namespace = found.is_a?(::Project) ? found.project_namespace : found

          namespace.self_and_ancestor_ids.include?(current_user.bot_namespace.id) &&
            can?(current_user, :"read_#{found.to_ability_name}", found)
        end

        def user_details(user)
          details = { id: user.id, username: user.username }
          # A gateway token can ask about any user, so it must not collect profiles
          details.merge!(name: user.name, public_email: user.public_email, email: user.email) unless delegated?
          details
        end

        # @note Every application an admin signs in to holds a token of theirs, often with
        #   only read_user, and could use it on an API that admits only admins.
        def admin_account?
          return false if delegated?
          return true if access_token.nil? || access_token.is_a?(::PersonalAccessToken)

          access_token.scopes.map(&:to_sym).intersect?(ADMIN_SCOPES)
        end
      end

      namespace :oc do
        desc 'Check access rules for a user or a guest' do
          detail 'Answers whether the caller meets the rules. A project or group access token with the ' \
            '`oc_access_check` scope checks a guest instead, or the user named by the `X-Unfurl-Check-User` header.'
          success code: 200
          failure [
            { code: 400, message: 'Bad request' },
            { code: 401, message: 'Unauthorized' },
            { code: 403, message: 'Forbidden' },
            { code: 429, message: 'Too many requests' }
          ]
          tags %w[access_checks]
        end
        params do
          requires :method, type: String, allow_blank: false,
            desc: 'HTTP method of the request to the gateway. `GET` and `HEAD` need the read level of a rule, ' \
              'any other method the write level.'
        end
        # rubocop:disable Gitlab/Authz/AvoidGranularTokenTodo -- this refuses granular tokens, on purpose
        route_setting :authorization, todo: 'The answer covers all that the user can access'
        # rubocop:enable Gitlab/Authz/AvoidGranularTokenTodo
        # GET only: a POST without a CSRF token loses the session cookie and
        # would be answered for a guest.
        get :access_check do
          header 'Cache-Control', 'private, no-store'

          current_user
          validate_headers!
          check_rate_limit!(:oc_access_check, scope: { token: access_token.id }) if gateway_token?

          if delegated?
            refuse_admin_rule!
            authorize_targets!
          end

          user = checked_user
          break present({ allowed: false }) if delegated? && user.nil?

          authtype = ::OC::Gitlab::Auth::GatewayAccess.new(
            rules.merge(targets.transform_values { |found| found&.id }), user,
            method: params[:method], admin_account: admin_account?
          ).authtype
          break present({ allowed: false }) unless authtype

          present({ allowed: true, authtype: authtype, user: user && user_details(user) }.compact)
        end
      end
    end
  end
end
