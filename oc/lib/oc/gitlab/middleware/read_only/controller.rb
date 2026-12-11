# frozen_string_literal: true

module OC
  module Gitlab
    module Middleware
      module ReadOnly
        module Controller
          extend ::Gitlab::Utils::Override

          OC_SIGN_IN_ROUTES = {
            'sessions' => %w[create],
            'oauth/tokens' => %w[create]
          }.freeze

          private

          # Signing in stays open in maintenance mode, by password, OAuth token or SSO.
          override :allowlisted_routes
          def allowlisted_routes
            super || oc_sign_in_route?
          end

          def oc_sign_in_route?
            return false unless request.post?

            # Calling route_hash may be expensive, so match the path first.
            if request_path.end_with?('/users/sign_in', '/oauth/token')
              OC_SIGN_IN_ROUTES[route_hash[:controller]]&.include?(route_hash[:action]) || false
            elsif request_path.start_with?(File.join(relative_url, 'users/auth/'))
              route_hash[:controller] == 'omniauth_callbacks'
            else
              false
            end
          end
        end
      end
    end
  end
end
