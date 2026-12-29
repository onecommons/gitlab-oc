# frozen_string_literal: true

module OC
  module Authn
    # What a user's pages and emails say about their wallet. Never starts an enrollment.
    class WalletConnection
      attr_reader :enrollment

      def initialize(user)
        @enrollments = CredentialEnrollment.for_user(user)
        @enrollment = enrollments.order(:id).last
      end

      # @note An unfinished one can still be bound to a wallet, if the first answer got lost
      def status
        return :none unless enrollment
        return enrollment.latest_expires ? :connected : :unfinished if enrollment.active?
        return :ending if enrollment.ending?

        next_start_on&.<=(Time.current.utc.to_date) ? :none : :waiting
      end

      def active?
        !!enrollment&.active?
      end

      # @note For a wallet that hasn't connected before
      def blocked?
        status.in?([:ending, :waiting])
      end

      # @note An estimate until the enrollment has ended. Returns nil if it's unknown, or never.
      def next_start_on
        date = CredentialEnrollment.next_start_on(enrollments)
        return date if date.nil? || enrollment.nil? || enrollment.ended?

        [date, last_day.next_day].max if last_day
      end

      # @note After it, no credential of the wallet works
      def last_day
        return enrollment.delete_after if enrollment.ended?

        enrollment.latest_expires
      end

      def replaceable?
        replacements_allowed > 0
      end

      def replacements_allowed
        ::Gitlab::CurrentSettings.oc_credentials_yearly_replacements
      end

      def replacements_used
        enrollments.recent_replacements.count
      end

      # @note True if the user waits because of the limit, and not for old credentials to expire
      def limit_reached?
        return false unless next_start_on

        next_start_on > [last_day&.next_day, Time.current.utc.to_date].compact.max
      end

      private

      attr_reader :enrollments
    end
  end
end
