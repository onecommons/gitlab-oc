# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # Checks that a request comes from the holder of a key (RFC 9449, section 4.3).
        #
        # Adapted from Doorkeeper::OAuth::DPoPProof by Gray Kemmey, MIT license:
        # https://github.com/doorkeeper-gem/doorkeeper/pull/1794, commit 376cfdf7. Changed to accept
        # only two algorithms and an exact address, and to accept each proof once. Once GitLab uses a
        # Doorkeeper version with DPoP, consider removing this.
        class DpopProof
          # The only algorithm for each curve.
          # TODO: Remove P-256 before the first release. It's only for wallets that don't use P-384 yet.
          ALGORITHMS = { 'P-384' => 'ES384', 'P-256' => 'ES256' }.freeze
          JWK_MEMBERS = %w[crv kty x y].freeze
          MAX_AGE = 300
          MAX_LENGTH = 4096
          JTI_LENGTH = 1..128

          # @note The address isn't taken from the request, whose Host header the sender chooses
          def initialize(request, url:, access_token: nil)
            @text = request.headers['DPoP'].to_s
            @method = request.request_method
            @url = url
            @access_token = access_token
          end

          # @note Returns the thumbprint of the key (RFC 7638), and uses the proof up:
          #   a second call for the same proof returns nil
          def verify
            return unless decode && valid_header? && valid_claims? && valid_signature?

            thumbprint = ::JWT::JWK::Thumbprint.new(jwk).generate
            thumbprint if first_use?(thumbprint)
          rescue ::JWT::DecodeError, OpenSSL::OpenSSLError, ArgumentError, TypeError
            nil
          end

          private

          attr_reader :text, :method, :url, :access_token, :claims, :header

          def decode
            # Several headers arrive joined with a comma
            return if text.empty? || text.length > MAX_LENGTH || text.include?(',')

            @claims, @header = ::JWT.decode(text, nil, false)
            claims.is_a?(Hash) && header.is_a?(Hash)
          end

          def valid_header?
            key = header['jwk']

            header['typ'] == 'dpop+jwt' &&
              key.is_a?(Hash) && key.keys.sort == JWK_MEMBERS && key.values.all?(String) &&
              key['kty'] == 'EC' && ALGORITHMS.key?(key['crv']) && header['alg'] == algorithm
          end

          def valid_claims?
            claims['htm'] == method && claims['htu'] == url && valid_time? && valid_token_hash? &&
              claims['jti'].is_a?(String) && JTI_LENGTH.cover?(claims['jti'].length)
          end

          def valid_time?
            claims['iat'].is_a?(Integer) && (claims['iat'] - Time.current.to_i).abs <= MAX_AGE
          end

          def valid_token_hash?
            return true if access_token.nil?

            claims['ath'] == Base64.urlsafe_encode64(Digest::SHA256.digest(access_token), padding: false)
          end

          def valid_signature?
            ::JWT.decode(text, jwk.verify_key, true, algorithms: [algorithm])
          end

          def algorithm
            ALGORITHMS[header['jwk']['crv']]
          end

          def jwk
            @jwk ||= ::JWT::JWK.import(header['jwk'])
          end

          # @note Kept for as long as the proof could be accepted, before and after its time
          def first_use?(thumbprint)
            key = "oc:dpop:#{thumbprint}:#{Digest::SHA256.hexdigest(claims['jti'])}"

            ::Gitlab::Redis::SharedState.with { |redis| redis.set(key, 1, nx: true, ex: 2 * MAX_AGE) }
          end
        end
      end
    end
  end
end
