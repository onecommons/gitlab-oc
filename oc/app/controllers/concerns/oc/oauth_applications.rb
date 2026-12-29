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

    # @note Only an application that an administrator chooses for the wallets can use the scope
    override :excluded_scopes
    def excluded_scopes
      return super if is_a?(::Admin::ApplicationsController)

      super + [::OC::Gitlab::Auth::OAuth::Wallet::SCOPE]
    end

    override :application_params
    def application_params
      super.tap { |params| params[:oc_access_policy_author] = current_user }
    end
  end
end
