# frozen_string_literal: true

module OC
  module Organizations
    module Transfer
      module UsersService
        extend ::Gitlab::Utils::Override

        private

        override :update_oauth_applications
        def update_oauth_applications(user_ids)
          super

          [::OC::Authn::OauthApplicationAccessPolicy, ::OC::Authn::OauthPairwiseApplication].each do |model|
            update_organization_id_for(model) do |relation|
              relation.for_applications(::Authn::OauthApplication.owned_by_users(user_ids))
            end
          end
        end
      end
    end
  end
end
