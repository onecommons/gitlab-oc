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

    [Net::OpenTimeout, Errno::ECONNREFUSED, SocketError, Gitlab::HTTP::SilentModeBlockedError].each do |error|
      stub_request(:post, url).to_raise(error)
      expect { described_class.new.issue(number, 'p') }.to raise_error(described_class::UnavailableError)
    end
  end

  describe '#end_enrollment' do
    let(:url) { 'http://127.0.0.1:8791/v1/end' }

    def end_with(status, answer)
      stub_request(:post, url).with(body: %({"enrollment":"#{number}"}))
        .to_return(status: status, body: answer.to_json)
      described_class.new.end_enrollment(number)
    end

    it 'returns the last day, or nil if the service has nothing', :aggregate_failures do
      expect(end_with(200, delete_after: '2027-02-28')).to eq(Date.new(2027, 2, 28))
      expect(end_with(404, error: 'unknown_enrollment')).to be_nil
    end

    it 'takes nothing else for an end', :aggregate_failures do
      expect { end_with(404, message: 'Not found') }.to raise_error(described_class::UnavailableError)
      expect { end_with(200, delete_after: nil) }.to raise_error(described_class::UnavailableError)
      expect { end_with(400, error: 'malformed') }.to raise_error(described_class::RefusedError)
    end
  end

  it 'is unavailable without a valid secret', :aggregate_failures do
    [RuntimeError, ArgumentError, Errno::ENOENT].each do |error|
      allow(described_class).to receive(:secret).and_raise(error)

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
