# frozen_string_literal: true

module OC
  module Authn
    # Checks a user's right to a credential and gets it from the signing service
    class IssueCredentialService
      REFUSALS = {
        not_a_person: 'not_a_person',
        unconfirmed_email: 'email_unconfirmed',
        new_account: 'account_too_new'
      }.freeze

      # The refusals that the wallet or its user can do something about
      SERVICE_REFUSALS = {
        'account_first' => 'invalid_credential_request',
        'bad_proof' => 'invalid_proof',
        'malformed' => 'invalid_proof',
        'other_wallet' => 'credential_request_denied',
        'stale_proof' => 'invalid_proof',
        'wrong_issuer_key' => 'invalid_proof'
      }.freeze

      OTHER_WALLET = 'other_wallet'
      RETRY_AFTER = 10.minutes
      RETRY_AFTER_LIMIT = 1.hour

      def initialize(user, proof)
        @user = user
        @proof = proof
      end

      def execute
        refusal = account_refusal
        return denied(refusal) if refusal
        return unavailable(RETRY_AFTER_LIMIT) if throttled?(:oc_credential_attempt)
        return unavailable(RETRY_AFTER_LIMIT) if day_used_up?

        enrollment = CredentialEnrollment.for(user)
        return denied(OTHER_WALLET) unless enrollment

        issue(enrollment)
      end

      private

      attr_reader :user, :proof

      def account_refusal
        return 'account_blocked' unless user.active?

        REFUSALS[::OC::Gitlab::Auth::OAuth::PairwiseSignIn.new(user).refusal]
      end

      def throttled?(key)
        ::Gitlab::ApplicationRateLimiter.throttled?(key, scope: { user: user })
      end

      # @note Not with `peek`, which only says whether more than the limit was used
      def day_used_up?
        limit = ::Gitlab::CurrentSettings.oc_credentials_daily_limit

        ::Gitlab::ApplicationRateLimiter.peek_count(:oc_credential, scope: { user: user }, threshold: nil)
          .to_i >= limit
      end

      def issue(enrollment)
        credential = ::OC::Gitlab::CredentialIssuer::Client.new.issue(enrollment.number, proof)

        # Counted only now, or an outage would use up the day. Other requests may have got here first.
        return unavailable(RETRY_AFTER_LIMIT) if throttled?(:oc_credential)

        # Before the wallet gets it: a lost wallet's credentials have to end before a new one starts
        first = enrollment.record_credential!(Date.iso8601(credential['expires'].to_s))
        ::NotificationService.new.oc_wallet_connected(enrollment) if first

        ServiceResponse.success(payload: { credential: credential })
      rescue ::OC::Gitlab::CredentialIssuer::Client::RefusedError => e
        refused(e.message)
      rescue ::OC::Gitlab::CredentialIssuer::Client::UnavailableError, Date::Error,
        ActiveRecord::RecordNotFound => e
        report(e.message)
        unavailable(RETRY_AFTER)
      end

      def refused(reason)
        return denied(OTHER_WALLET) if reason == OTHER_WALLET

        error = SERVICE_REFUSALS[reason]
        return ServiceResponse.error(message: error, reason: :bad_request) if error

        report(reason)
        unavailable(RETRY_AFTER)
      end

      # @note Without the enrollment's number, because the log also names the user
      def report(reason)
        ::Gitlab::AppLogger.error(message: "The signing service gave no credential: #{reason.truncate(100)}")
      end

      def denied(reason)
        ServiceResponse.error(message: 'credential_request_denied', reason: :bad_request,
          payload: { unfurl_reason: reason })
      end

      def unavailable(retry_after)
        ServiceResponse.error(message: nil, reason: :unavailable, payload: { retry_after: retry_after.to_i })
      end
    end
  end
end
