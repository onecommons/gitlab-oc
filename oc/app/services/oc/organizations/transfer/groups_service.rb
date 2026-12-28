# frozen_string_literal: true

module OC
  module Organizations
    module Transfer
      module GroupsService
        extend ::Gitlab::Utils::Override

        private

        override :transfer_oauth_applications
        def transfer_oauth_applications(namespace_ids)
          super

          [::OC::Authn::OauthApplicationAccessPolicy, ::OC::Authn::OauthPairwiseApplication].each do |model|
            update_organization_id_for(model) do |relation|
              relation.for_applications(::Authn::OauthApplication.owned_by_namespaces(namespace_ids))
            end
          end
        end
      end
    end
  end
end
