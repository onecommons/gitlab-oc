# frozen_string_literal: true

module OC
  module OauthApplications
    extend ::Gitlab::Utils::Override

    override :permitted_params
    def permitted_params
      super + [
        :oc_pairwise_ids, :oc_pairwise_ids_from,
        { oc_access_policy_attributes: ::OC::Authn::OauthApplicationAccessPolicy::SETTINGS }
      ]
    end

    protected

    override :application_params
    def application_params
      super.tap { |params| params[:oc_access_policy_author] = current_user }
    end
  end
end
