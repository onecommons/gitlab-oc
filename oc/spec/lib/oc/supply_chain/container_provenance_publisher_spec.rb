# frozen_string_literal: true

require 'spec_helper'

RSpec.describe SupplyChain::ContainerProvenancePublisher, feature_category: :artifact_security do
  include_context 'with mocked cosign execution'

  let(:hash) { '5db1fee4b5703808c48078a76768b155b421b210c0761cd6a5d223f4d99f1eaa' }
  let(:image_digest) { "sha256:#{hash}" }
  let(:registry_enabled) { true }
  let(:yaml_variables) do
    [
      { key: 'IMAGE_DIGEST', value: image_digest, public: true },
      { key: 'ATTEST_METHOD', value: 'SIGSTORE', public: true }
    ]
  end

  before do
    allow(Gitlab::Ci::JwtV2).to receive(:for_build).and_return(id_token)
    stub_container_registry_config(enabled: registry_enabled, api_url: 'http://registry', host_port: 'registry')
  end

  describe '#publish' do
    subject(:publish) { described_class.new(build).publish }

    def stub_manifest(repository, status, digest: hash)
      stub_request(:head, "http://registry/v2/#{repository.path}/manifests/sha256:#{digest}").to_return(status: status)
    end

    shared_examples 'a refused digest' do
      it 'records a failed attestation without signing', :aggregate_failures do
        allow(Gitlab::AppJsonLogger).to receive(:info)
        expect(Gitlab::Popen).not_to receive(:popen_with_detail)

        attestations, success = publish

        expect(success).to be(false)
        expect(attestations).to contain_exactly(
          an_object_having_attributes(subject_digest: hash, status: 'error', project_id: project.id)
        )
        expect(Gitlab::AppJsonLogger).to have_received(:info).with(a_hash_including(
          message: "Image digest not found in the project's container registry", hash: hash, build_id: build.id
        ))
      end
    end

    context 'when the project has no container repositories' do
      it_behaves_like 'a refused digest'
    end

    context 'when only another project has the image' do
      before do
        stub_manifest(create(:container_repository), 200)
      end

      it_behaves_like 'a refused digest'
    end

    context 'when the project has container repositories' do
      let!(:first_repository) { create(:container_repository, project: project) }
      let!(:second_repository) { create(:container_repository, project: project) }

      it 'signs a digest that any of them holds', :aggregate_failures do
        stub_manifest(first_repository, 404)
        stub_manifest(second_repository, 200)

        attestations, success = publish

        expect(success).to be(true)
        expect(attestations).to contain_exactly(an_object_having_attributes(subject_digest: hash, status: 'success'))
      end

      context 'when none of them holds the digest' do
        before do
          stub_manifest(first_repository, 404)
          stub_manifest(second_repository, 404)
        end

        it_behaves_like 'a refused digest'
      end

      context 'when the container registry is disabled' do
        let(:registry_enabled) { false }

        it_behaves_like 'a refused digest'
      end

      it 'raises when the registry fails, and records nothing', :aggregate_failures do
        stub_manifest(first_repository, 503)

        expect { publish }.to raise_error(ContainerRegistry::Client::OCManifestLookupError)
        expect(SupplyChain::Attestation.for_project(project.id)).to be_empty
      end

      context 'when the digest is malformed' do
        let(:image_digest) { "../../#{'a' * 64}" }

        it 'does not ask the registry' do
          allow(Gitlab::ErrorTracking).to receive(:track_and_raise_for_dev_exception)

          _, success = publish

          expect(success).to be(false)
          expect(a_request(:any, /registry/)).not_to have_been_made
        end
      end
    end
  end
end
