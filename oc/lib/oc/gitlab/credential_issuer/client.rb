# frozen_string_literal: true

module OC
  module Gitlab
    module CredentialIssuer
      # Calls the service that signs anonymous credentials. It never gets a name, an email
      # address or an account ID, only the number of an enrollment.
      class Client
        include ::Gitlab::JwtAuthenticatable

        SECRET_PATH_KEY = 'UNFURL_CREDENTIAL_ISSUER_SECRET_FILE'
        ISSUER = 'gitlab'
        AUDIENCE = 'unfurl-credential-issuer'
        TOKEN_LIFETIME = 60
        TIMEOUT = 10
        MAX_BYTES = 64.kilobytes

        # What users have confirmed. A change of its meaning needs a new version, here and in the public record.
        CONDITIONS = [{ name: 'email_verified', version: 1 }].freeze

        UNKNOWN_ENROLLMENT = 'unknown_enrollment'

        UnavailableError = Class.new(StandardError)

        # The service's own word for why it refused
        RefusedError = Class.new(StandardError)

        def self.secret_path
          ENV[SECRET_PATH_KEY].presence || Rails.root.join('.gitlab_credential_issuer_secret').to_s
        end

        # @note Returns the credential as the service sent it
        def issue(enrollment_number, proof)
          answer = call('/v1/credential',
            conditions: CONDITIONS, enrollment: enrollment_number, facts: {}, proof: proof)
          credential = answer['credential']
          raise UnavailableError, 'no credential in the answer' unless credential.is_a?(Hash)

          credential
        end

        # @note Returns the last day of the enrollment's credentials, or nil if the service has none.
        #   Asking again gives the same answer.
        def end_enrollment(enrollment_number)
          Date.iso8601(call('/v1/end', enrollment: enrollment_number)['delete_after'].to_s)
        rescue RefusedError => e
          raise unless e.message == UNKNOWN_ENROLLMENT
        rescue Date::Error
          raise UnavailableError, 'no last day in the answer'
        end

        private

        # @note The members have to be sorted by name, and the token covers the exact bytes
        def call(path, members)
          body = JSON.generate(members) # rubocop:disable Gitlab/Json -- the service accepts one spelling only
          response = ::Gitlab::HTTP.post(
            ::Gitlab::Utils.append_path(::Gitlab::CurrentSettings.oc_credentials_service_url, path),
            body: body,
            headers: { 'Content-Type' => 'application/json', 'Authorization' => "Bearer #{token(body)}" },
            allow_local_requests: true, # an administrator chose the address
            follow_redirects: false,
            timeout: TIMEOUT,
            max_bytes: MAX_BYTES
          )

          read(response)
        rescue *::Gitlab::HTTP::HTTP_ERRORS, ::Gitlab::HTTP::BlockedUrlError,
          ::Gitlab::HTTP::SilentModeBlockedError, SystemCallError => e
          # Its message can hold the address, but no part of the request
          raise UnavailableError, e.class.name
        end

        def read(response)
          answer = ::Gitlab::Json.safe_parse(response.body)
          raise UnavailableError, "status #{response.code}" unless answer.is_a?(Hash)
          return answer if response.code == 200
          raise RefusedError, answer['error'] if answer['error'].is_a?(String)

          raise UnavailableError, "status #{response.code}"
        rescue JSON::ParserError
          raise UnavailableError, "status #{response.code}"
        end

        def token(body)
          now = Time.current.to_i

          ::JWT.encode(
            { iss: ISSUER, aud: AUDIENCE, iat: now, exp: now + TOKEN_LIFETIME,
              body_sha256: Digest::SHA256.hexdigest(body) },
            secret, 'HS256')
        end

        def secret
          self.class.secret
        rescue RuntimeError, ArgumentError
          raise UnavailableError, 'no valid secret in the file'
        end
      end
    end
  end
end
