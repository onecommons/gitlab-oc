# frozen_string_literal: true

require 'spec_helper'

RSpec.describe ContainerRegistry::Client, feature_category: :container_registry do
  include_context 'container registry client'

  describe '#oc_manifest_exists?' do
    subject(:exists) { client.oc_manifest_exists?('group/project', digest) }

    let(:digest) { "sha256:#{'a' * 64}" }
    let(:url) { "#{registry_api_url}/v2/group/project/manifests/#{digest}" }

    it 'is true when the registry has the manifest' do
      stub_request(:head, url).with(headers: headers_with_accept_types).to_return(status: 200)

      expect(exists).to be(true)
    end

    it 'is false when the registry does not have it' do
      stub_request(:head, url).to_return(status: 404)

      expect(exists).to be(false)
    end

    it 'raises on any other answer' do
      stub_request(:head, url).to_return(status: 503)

      expect { exists }.to raise_error(described_class::OCManifestLookupError, /503/)
    end
  end
end
