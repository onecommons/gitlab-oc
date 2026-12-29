# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # The one-time values that wallets put into their requests for credentials
        module CredentialNonce
          LIFETIME = 300.seconds
          FORMAT = /\A[A-Za-z0-9_-]{43}\z/

          class << self
            def create
              SecureRandom.urlsafe_base64(32).tap do |nonce|
                ::Gitlab::Redis::SharedState.with { |redis| redis.set(key(nonce), 1, ex: LIFETIME.to_i) }
              end
            end

            # @note Deleting says whether it was there, so of two requests at once only one gets true
            def use(nonce)
              return false unless nonce.is_a?(String) && nonce.valid_encoding? && FORMAT.match?(nonce)

              ::Gitlab::Redis::SharedState.with { |redis| redis.del(key(nonce)) } == 1
            end

            private

            def key(nonce)
              "oc:credential_nonce:#{nonce}"
            end
          end
        end
      end
    end
  end
end
