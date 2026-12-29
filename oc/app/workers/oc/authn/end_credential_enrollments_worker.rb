# frozen_string_literal: true

module OC
  module Authn
    # Tells the signing service which wallets have ended, again and again until it answers
    class EndCredentialEnrollmentsWorker
      include ApplicationWorker
      include CronjobQueue # rubocop:disable Scalability/CronWorkerContext -- covers all users

      data_consistency :sticky
      feature_category :system_access
      worker_has_external_dependencies!
      idempotent!

      LIMIT = 100

      # @note Also while credentials are turned off: what has started still has to end
      def perform
        ended = 0
        client = ::OC::Gitlab::CredentialIssuer::Client.new

        CredentialEnrollment.end_of_deleted_users
        CredentialEnrollment.next_to_end(LIMIT).each do |enrollment|
          enrollment.confirm_end!(client.end_enrollment(enrollment.number))
          ended += 1
        rescue ::OC::Gitlab::CredentialIssuer::Client::RefusedError => e
          report(e)
        end

        CredentialEnrollment.delete_old
      rescue ::OC::Gitlab::CredentialIssuer::Client::UnavailableError => e
        # The next run tries again
        report(e)
      ensure
        log_extra_metadata_on_done(:ended_enrollments, ended)
      end

      private

      def report(error)
        ::Gitlab::AppLogger.error(
          message: "The signing service did not end an enrollment: #{error.message.truncate(100)}")
      end
    end
  end
end
