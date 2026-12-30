# frozen_string_literal: true

module OC
  module JwksController
    extend ::Gitlab::Utils::Override

    private

    override :provider_response
    def provider_response
      response = super.merge(subject_types_supported: %w[public pairwise])

      if ::OC::Gitlab::Auth::OAuth::Wallet.enabled?
        response[:dpop_signing_alg_values_supported] = ::OC::Gitlab::Auth::OAuth::DpopProof::ALGORITHMS.values
      else
        response[:scopes_supported] -= [::OC::Gitlab::Auth::OAuth::Wallet::SCOPE]
      end

      response
    end
  end
end
