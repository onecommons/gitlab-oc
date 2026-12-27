# frozen_string_literal: true

module OC
  module ContainerRegistry
    module Client
      OCManifestLookupError = Class.new(StandardError)

      # @note Upstream's lookups return nil for a missing manifest and for a
      #   registry error alike.
      def oc_manifest_exists?(name, reference)
        response = faraday.head("/v2/#{name}/manifests/#{reference}")

        return true if response.success?
        return false if response.status == 404

        raise OCManifestLookupError, "registry answered #{response.status} for a manifest in #{name}"
      end
    end
  end
end
