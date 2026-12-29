# frozen_string_literal: true

module OC
  module Organizations
    module HardDeleteService
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      prepended do
        handles_removal_of :oc_oauth_application_access_policies, :oc_oauth_pairwise_applications,
          by: :oc_delete_oauth_applications
      end

      private

      # @note Runs in the transaction that destroys the organization
      override :delete_organization_users
      def delete_organization_users
        oc_delete_oauth_applications

        super
      end

      # @note The foreign keys to the organization don't cascade, so that an application never
      #   outlives its access rules. The rows go with their applications.
      def oc_delete_oauth_applications
        ::Authn::OauthApplication.oc_delete_for_organization(organization)
      end
    end
  end
end
