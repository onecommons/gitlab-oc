# frozen_string_literal: true

module OC
  module Oauth
    # Gives anonymous credentials to wallets (OpenID4VCI 1.0)
    class CredentialsController < ::ApplicationController
      feature_category :system_access

      skip_before_action :authenticate_user!
      # Wallets send no cookies. The token is tied to a key instead.
      skip_before_action :verify_authenticity_token

      before_action :check_enabled
      before_action :check_nonce_rate_limit, only: [:nonce]
      before_action :check_token, only: [:create]

      def metadata
        expires_in 1.hour, public: true

        render json: metadata_response
      end

      def nonce
        no_store

        render json: { c_nonce: ::OC::Gitlab::Auth::OAuth::CredentialNonce.create }
      end

      def create
        credential_request = ::OC::Gitlab::Auth::OAuth::CredentialRequest.new(request.raw_post)
        return render_error(credential_request.error) if credential_request.error

        fresh = ::OC::Gitlab::Auth::OAuth::CredentialNonce.use(credential_request.nonce)
        return render_error('invalid_nonce') unless fresh

        result = ::OC::Authn::IssueCredentialService.new(@token.resource_owner, credential_request.proof).execute
        return render_refusal(result) if result.error?

        no_store
        render json: { credentials: [{ credential: result[:credential] }] }
      end

      private

      def check_enabled
        render_404 unless ::OC::Gitlab::Auth::OAuth::Wallet.enabled?
      end

      def check_nonce_rate_limit
        check_rate_limit!(:oc_credential_nonce, scope: { ip: request.ip }) do
          response.headers['Retry-After'] =
            ::Gitlab::ApplicationRateLimiter.period_for(:oc_credential_nonce).to_i.to_s
          no_store
          head :too_many_requests
        end
      end

      # @note GitLab's own token checks know only bearer tokens, and refuse this one
      def check_token
        return render_unauthorized if request.authorization.blank?

        value = request.authorization[/\ADPoP ([^\s,]+)\z/i, 1]
        @token = value && ::OauthAccessToken.by_token(value)
        return render_unauthorized('invalid_token') unless valid_token?

        thumbprint = ::OC::Gitlab::Auth::OAuth::DpopProof
          .new(request, url: endpoint_url('/oauth/credential'), access_token: value).verify
        return render_unauthorized('invalid_dpop_proof') unless thumbprint
        return render_unauthorized('invalid_token') unless @token.oc_dpop_binding.held_by?(thumbprint)

        render_error('insufficient_scope', status: :forbidden) unless @token.oc_wallet_token?
      end

      def valid_token?
        @token && !@token.revoked? && !@token.expired? && @token.oc_dpop_binding && @token.resource_owner &&
          ::OC::Gitlab::Auth::OAuth::Wallet.application?(@token.application)
      end

      def render_unauthorized(error = nil)
        challenge = %(DPoP algs="#{::OC::Gitlab::Auth::OAuth::DpopProof::ALGORITHMS.values.join(' ')}")
        challenge += %(, error="#{error}") if error
        response.headers['WWW-Authenticate'] = challenge

        render_error(error, status: :unauthorized)
      end

      def render_refusal(result)
        return render_error(result.message, **result.payload) unless result.reason == :unavailable

        response.headers['Retry-After'] = result[:retry_after].to_s
        render_error(nil, status: :service_unavailable)
      end

      def render_error(error, status: :bad_request, **members)
        no_store

        render json: { error: error, **members }.compact, status: status
      end

      def no_store
        response.headers['Cache-Control'] = 'no-store'
      end

      def metadata_response
        {
          credential_issuer: ::Gitlab.config.gitlab.url,
          credential_endpoint: endpoint_url('/oauth/credential'),
          nonce_endpoint: endpoint_url('/oauth/credential_nonce'),
          display: [{ name: ::Gitlab.config.gitlab.host, locale: 'en' }],
          credential_configurations_supported: {
            'cloud.unfurl.account.v1' => configuration('account', 'bbs-nym-07-sha256', 'Recognition and quotas'),
            'cloud.unfurl.visit.v1' => configuration('visit', 'bbs-blind-07-sha256', 'Anonymous visits')
          }
        }
      end

      def configuration(kind, algorithm, name)
        proof_type = ::OC::Gitlab::Auth::OAuth::CredentialRequest::PROOF_TYPE

        {
          format: 'vnd.unfurl.bbs-credential.v1+json',
          kind: kind,
          scope: ::OC::Gitlab::Auth::OAuth::Wallet::SCOPE,
          cryptographic_binding_methods_supported: [proof_type],
          credential_signing_alg_values_supported: [algorithm],
          proof_types_supported: { proof_type => { proof_signing_alg_values_supported: ['ML-DSA-65'] } },
          credential_metadata: { display: [{ name: name, locale: 'en' }] }
        }
      end

      # @note From the configured address, because the sender chooses the Host header
      def endpoint_url(path)
        ::Gitlab::Utils.append_path(::Gitlab.config.gitlab.url, path)
      end
    end
  end
end
