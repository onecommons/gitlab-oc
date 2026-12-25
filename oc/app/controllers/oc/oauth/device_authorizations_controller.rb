# frozen_string_literal: true

module OC
  module Oauth
    module DeviceAuthorizationsController
      extend ActiveSupport::Concern

      prepended do
        before_action :oc_enforce_access_policy, only: [:authorize] # rubocop:disable Rails/LexicallyScopedActionFilter -- upstream's action
      end

      private

      def oc_enforce_access_policy
        return if device_grant.nil? || device_grant.expired?
        return if ::OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(device_grant.application, current_user)

        # Bound to the user but not approved: the device's next poll applies the
        # rules again and is told access_denied, instead of waiting for the code to expire.
        scopes = granular_application? ? ::Gitlab::Auth::GRANULAR_SCOPE.to_s : device_grant.scopes.to_s
        device_grant.update!(user_code: nil, resource_owner_id: current_user.id, scopes: scopes)

        message = s_('OAuthApplication|You do not have access to this application.')
        respond_to do |format|
          format.html { redirect_to oauth_device_authorizations_index_url, alert: message }
          format.json { render json: { errors: [message] }, status: :forbidden }
        end
      end
    end
  end
end
