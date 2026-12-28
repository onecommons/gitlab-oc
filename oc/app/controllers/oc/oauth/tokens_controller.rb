# frozen_string_literal: true

module OC
  module Oauth
    module TokensController
      extend ::Gitlab::Utils::Override

      private

      # @note Upstream's answer says what state the user's organization is in
      override :render_organization_maintenance_mode_error
      def render_organization_maintenance_mode_error(organization)
        return super unless exchanged_grant_or_token.application&.oc_pairwise?

        render json: { error: 'temporarily_unavailable', error_description: _('Try again later.') },
          status: :service_unavailable
      end
    end
  end
end
