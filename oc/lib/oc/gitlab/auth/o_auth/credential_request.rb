# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # What a wallet sends to ask for a credential (OpenID4VCI 1.0, section 8.2)
        class CredentialRequest
          MAX_BYTES = 16.kilobytes
          PROOF_TYPE = 'cloud.unfurl.bbs-commitment.v1'
          # The names in the metadata, and what each is called at the signing service
          CONFIGURATIONS = { 'cloud.unfurl.account.v1' => 'account', 'cloud.unfurl.visit.v1' => 'visit' }.freeze

          attr_reader :error, :proof, :nonce

          def initialize(text)
            @error = read(text)
          end

          private

          def read(text)
            body = parse(text)
            return 'invalid_credential_request' unless body && valid_members?(body)

            configuration = body['credential_configuration_id']
            return 'unknown_credential_configuration' unless CONFIGURATIONS.key?(configuration)

            @proof = only_proof(body['proofs'])
            payload = proof_payload
            return 'invalid_proof' unless payload && payload['credential_configuration_id'] == configuration

            @nonce = payload['nonce']
            nil
          end

          def parse(text)
            return if text.bytesize > MAX_BYTES

            body = ::Gitlab::Json.safe_parse(text.dup.force_encoding(Encoding::UTF_8))
            body if body.is_a?(Hash)
          rescue JSON::ParserError, EncodingError
            nil
          end

          def valid_members?(body)
            body['credential_configuration_id'].is_a?(String) && !body.key?('credential_identifier')
          end

          def only_proof(proofs)
            return unless proofs.is_a?(Hash) && proofs.keys == [PROOF_TYPE]

            list = proofs[PROOF_TYPE]
            list.first if list.is_a?(Array) && list.one? && list.first.is_a?(String)
          end

          # @note Not verified. The signing service checks the signature.
          def proof_payload
            return unless proof

            payload, _header = ::JWT.decode(proof, nil, false)
            payload if payload.is_a?(Hash)
          rescue ::JWT::DecodeError
            nil
          end
        end
      end
    end
  end
end
