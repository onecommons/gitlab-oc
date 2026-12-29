# frozen_string_literal: true

namespace :gitlab do
  namespace :oc do
    desc 'GitLab | OC | Give up on telling the signing service about the wallets of deleted users in an organization'
    task :give_up_credential_enrollments, [:organization_id] => :gitlab_environment do |_, args|
      organization = Organizations::Organization.find(args.fetch(:organization_id))
      deleted = OC::Authn::CredentialEnrollment.in_organization(organization).of_deleted_users.delete_all

      puts "Gave up on #{deleted} wallets. The signing service keeps what it stores about them."
    end
  end
end
