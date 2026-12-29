# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::CredentialIssuer::Client, :freeze_time, feature_category: :system_access do
  let(:secret) { SecureRandom.random_bytes(32) }
  let(:url) { 'http://127.0.0.1:8791/v1/credential' }
  let(:number) { 'a' * 32 }

  subject(:issue) { described_class.new.issue(number, 'the-proof') }

  before do
    stub_application_setting(oc_credentials_service_url: 'http://127.0.0.1:8791',
      allow_local_requests_from_web_hooks_and_services: false)
    allow(described_class).to receive(:secret).and_return(secret)
  end

  it 'signs the exact body, whose members are sorted', :aggregate_failures do
    sent = nil
    stub_request(:post, url).to_return do |request|
      sent = request
      { status: 200, body: { credential: { a: 1 } }.to_json }
    end

    expect(issue).to eq('a' => 1)
    expect(sent.body).to eq('{"conditions":[{"name":"email_verified","version":1}],' \
      "\"enrollment\":\"#{number}\",\"facts\":{},\"proof\":\"the-proof\"}")

    claims, header = JWT.decode(sent.headers['Authorization'].delete_prefix('Bearer '), secret, true,
      algorithm: 'HS256')
    now = Time.current.to_i
    expect(header).to eq('alg' => 'HS256')
    expect(claims).to eq('iss' => 'gitlab', 'aud' => 'unfurl-credential-issuer', 'iat' => now, 'exp' => now + 60,
      'body_sha256' => Digest::SHA256.hexdigest(sent.body))
  end

  it 'passes on why the service refused' do
    stub_request(:post, url).to_return(status: 409, body: { error: 'other_wallet' }.to_json)

    expect { issue }.to raise_error(described_class::RefusedError, 'other_wallet')
  end

  it 'treats every other answer, and none, as unavailable', :aggregate_failures do
    [
      { status: 200, body: 'text' }, { status: 200, body: '{}' }, { status: 200, body: '[]' },
      { status: 502, body: '<html>' }, { status: 500, body: '{}' }, { status: 302, headers: { Location: url } },
      { status: 200, body: "\"#{'a' * 65.kilobytes}\"" }
    ].each do |answer|
      stub_request(:post, url).to_return(answer)
      expect { described_class.new.issue(number, 'p') }.to raise_error(described_class::UnavailableError)
    end

    [Net::OpenTimeout, Errno::ECONNREFUSED, SocketError].each do |error|
      stub_request(:post, url).to_raise(error)
      expect { described_class.new.issue(number, 'p') }.to raise_error(described_class::UnavailableError)
    end
  end

  it 'reads the secret from the file that the environment names', :aggregate_failures do
    allow(described_class).to receive(:secret).and_call_original
    described_class.clear_memoization(:secret)

    Tempfile.create('secret') do |file|
      file.write(Base64.strict_encode64(secret))
      file.flush
      stub_env('UNFURL_CREDENTIAL_ISSUER_SECRET_FILE', file.path)

      expect(described_class.secret).to eq(secret)
    end
  ensure
    described_class.clear_memoization(:secret)
  end
end
