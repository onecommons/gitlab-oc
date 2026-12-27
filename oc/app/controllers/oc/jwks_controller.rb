# frozen_string_literal: true

module OC
  module JwksController
    extend ::Gitlab::Utils::Override

    private

    override :provider_response
    def provider_response
      super.merge(subject_types_supported: %w[public pairwise])
    end
  end
end
