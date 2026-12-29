# frozen_string_literal: true

module OC
  module Organizations
    module Transfer
      module UsersService
        extend ActiveSupport::Concern
        extend ::Gitlab::Utils::Override

        class_methods do
          extend ::Gitlab::Utils::Override

          # @note Upstream finds the user by the class name "User", which means OC::User in this namespace
          override :migratable_models
          def migratable_models
            super - [::OC::Authn::CredentialEnrollment]
          end
        end

        private

        override :update_associated_organization_ids
        def update_associated_organization_ids(user_ids)
          super

          update_organization_id_for(::OC::Authn::CredentialEnrollment) { |relation| relation.for_user(user_ids) }
        end

        override :update_oauth_applications
        def update_oauth_applications(user_ids)
          super

          [::OC::Authn::OauthApplicationAccessPolicy, ::OC::Authn::OauthPairwiseApplication].each do |model|
            update_organization_id_for(model) do |relation|
              relation.for_applications(::Authn::OauthApplication.owned_by_users(user_ids))
            end
          end
        end

        override :update_oauth_access_tokens
        def update_oauth_access_tokens(user_ids)
          super

          update_organization_id_for(::OC::Authn::OauthDpopBinding) do |relation|
            relation.for_active_tokens_of(user_ids)
          end
        end
      end
    end
  end
end
