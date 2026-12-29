# frozen_string_literal: true

module OC
  module Organizations
    module HardDeleteService
      extend ActiveSupport::Concern
      extend ::Gitlab::Utils::Override

      prepended do
        handles_removal_of :oc_oauth_application_access_policies, :oc_oauth_pairwise_applications,
          by: :oc_delete_oauth_applications
        handles_removal_of :oc_credential_enrollments, by: :oc_delete_credential_enrollments
      end

      private

      # @note Runs in the transaction that destroys the organization
      override :delete_organization_users
      def delete_organization_users
        oc_delete_oauth_applications
        oc_delete_credential_enrollments

        super
      end

      # @note Called wherever a deletion can still be refused
      override :homed_users_error
      def homed_users_error
        super || oc_credential_enrollments_error
      end

      def oc_credential_enrollments_error
        return unless ::OC::Authn::CredentialEnrollment.in_organization(organization).not_ended.exists?

        s_('AnonymousCredentials|The wallets of deleted users are still being disconnected. Try again later.')
      end

      # @note Leaves one that still has to end, and then the organization stays too
      def oc_delete_credential_enrollments
        ::OC::Authn::CredentialEnrollment.in_organization(organization).ended.delete_all
      end

      # @note The foreign keys to the organization don't cascade, so that an application never
      #   outlives its access rules. The rows go with their applications.
      def oc_delete_oauth_applications
        ::Authn::OauthApplication.oc_delete_for_organization(organization)
      end
    end
  end
end
