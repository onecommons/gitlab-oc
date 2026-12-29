# frozen_string_literal: true

module OC
  # rubocop:disable Gitlab/BoundedContexts -- has to match the module it prepends
  module PersonalAccessTokens
    module CreateService
      extend ::Gitlab::Utils::Override

      private

      # @note ResourceAccessTokens::CreateService hands over to this service, which would date the token again.
      override :pat_expiration
      def pat_expiration
        return params[:expires_at].presence if target_user.project_bot? && params[:name] == ::OC::PROJECT_TOKEN_NAME

        super
      end
    end
  end
  # rubocop:enable Gitlab/BoundedContexts
end
