# frozen_string_literal: true

module OC
  module SupplyChain
    module ContainerProvenancePublisher
      extend ::Gitlab::Utils::Override

      OC_SHA256_REGEX = /\A\h{64}\z/

      private

      # @note The job reports IMAGE_DIGEST itself, so without this check it could
      #   have provenance signed for an image it never pushed. A registry error
      #   is raised, not refused, so that Sidekiq retries the job.
      override :attest_container
      def attest_container(hash)
        # Upstream rejects a malformed digest.
        return super if !OC_SHA256_REGEX.match?(hash) || oc_pushed_to_project?(hash)

        log(message: "Image digest not found in the project's container registry", hash: hash)

        [persist_error_attestation(subject_digest: hash), false]
      end

      def oc_pushed_to_project?(hash)
        return false unless ::Gitlab.config.registry.enabled

        # rubocop:disable Gitlab/ModuleWithInstanceVariables -- set by the class this module is prepended to
        repositories = @build.project.container_repositories
        # rubocop:enable Gitlab/ModuleWithInstanceVariables

        repositories.find_each.any? do |repository|
          repository.client.oc_manifest_exists?(repository.path, "sha256:#{hash.downcase}")
        end
      end
    end
  end
end
