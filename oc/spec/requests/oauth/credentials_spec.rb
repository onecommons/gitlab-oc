# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Credentials for wallets', :clean_gitlab_redis_shared_state, :clean_gitlab_redis_rate_limiting,
  feature_category: :system_access do
  include OcDpopHelpers

  shared_cases = Gitlab::Json.safe_parse(
    File.read(File.expand_path('../../fixtures/oauth/credential_cases.json', __dir__)))

  requests = shared_cases['wallet_requests']

  let_it_be_with_reload(:user) { create(:user, created_at: 1.month.ago) }
  let_it_be_with_reload(:wallet) do
    create(:oauth_application, owner: nil, name: 'Wallet', scopes: 'cloud.unfurl.credential', confidential: false,
      redirect_uri: 'http://127.0.0.1/callback')
  end

  let(:enabled) { true }
  let(:service_url) { 'http://127.0.0.1:8791/v1/credential' }
  let(:credential) { { 'type' => 'unfurl-credential/1', 'kind' => 'account', 'expires' => '2027-01-31' } }
  let(:enrollments) { OC::Authn::CredentialEnrollment.where(user: user) }

  before do
    stub_config_setting(url: 'https://unfurl.example', host: 'unfurl.example')
    stub_application_setting(oc_credentials_enabled: enabled, oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'http://127.0.0.1:8791')
    allow(OC::Gitlab::CredentialIssuer::Client).to receive(:secret).and_return('s' * 32)
    stub_service(200, credential: credential)
  end

  def stub_service(status, answer)
    stub_request(:post, service_url).to_return(status: status, body: answer.to_json)
  end

  def store_token(value, scope: 'cloud.unfurl.credential', application: wallet, thumbprint: nil)
    token = create(:oauth_access_token, application: application, resource_owner: user, scopes: scope,
      expires_in: 7200)
    token.update_column(:token, OauthAccessToken.secret_strategy.transform_secret(value))
    OC::Authn::OauthDpopBinding.bind!(token, thumbprint) if thumbprint
    token
  end

  def store_nonce(nonce)
    Gitlab::Redis::SharedState.with { |redis| redis.set("oc:credential_nonce:#{nonce}", 1, ex: 300) }
  end

  def challenge
    response.headers['WWW-Authenticate']
  end

  describe 'the shared cases' do
    before do
      travel_to(Time.at(requests['now']).utc)
      user.update_columns(created_at: 1.month.ago, confirmed_at: 1.month.ago)
    end

    def set_account(rule)
      case rule
      when 'email_unconfirmed' then user.update_columns(confirmed_at: nil)
      when 'account_too_new' then user.update_columns(created_at: Time.current)
      when 'account_blocked' then user.block!
      when 'not_a_person' then user.update_columns(user_type: :service_account)
      end
    end

    requests['cases'].each do |entry|
      it entry['name'], :aggregate_failures do
        state = entry['state']
        store_token(state.dig('token', 'value'), scope: state.dig('token', 'scope'),
          thumbprint: state.dig('token', 'jkt'))
        state['nonces'].each { |nonce| store_nonce(nonce) }
        state['used_jti'].each do |jti|
          key = "oc:dpop:#{state.dig('token', 'jkt')}:#{Digest::SHA256.hexdigest(jti)}"
          Gitlab::Redis::SharedState.with { |redis| redis.set(key, 1) }
        end
        set_account(state['account'])
        stub_service(409, error: state['service']) if state['service'].present?

        post '/oauth/credential', params: entry['body'], headers: {
          'Authorization' => entry['authorization'].presence, 'DPoP' => entry['dpop'].presence,
          'Content-Type' => 'application/json'
        }.compact

        expect(response).to have_gitlab_http_status(entry['status'])
        expect(json_response['error'].to_s).to eq(entry['error'])
        expect(json_response['unfurl_reason'].to_s).to eq(entry['reason'])
        expect(response.headers['Cache-Control']).to eq('no-store')

        case entry['status']
        when 200
          expect(json_response).to eq('credentials' => [{ 'credential' => credential }])
        when 401
          expected = 'DPoP algs="ES384 ES256"'
          expected += %(, error="#{entry['error']}") if entry['error'].present?
          expect(challenge).to eq(expected)
        when 503
          expect(response.headers['Retry-After'].to_i).to be_positive
        end
      end
    end
  end

  describe 'a request' do
    let(:key) { dpop_key }
    let(:url) { 'https://unfurl.example/oauth/credential' }

    before do
      store_token('the-token', thumbprint: dpop_thumbprint(key))
    end

    def new_nonce
      post '/oauth/credential_nonce'
      json_response['c_nonce']
    end

    def body(nonce, configuration: 'cloud.unfurl.account.v1')
      proof = JWT.encode({ credential_configuration_id: configuration, nonce: nonce }, 'any', 'HS256')

      { credential_configuration_id: configuration, proofs: { 'cloud.unfurl.bbs-commitment.v1': [proof] } }.to_json
    end

    def ask(text = body(new_nonce), token: 'the-token', proof_key: key)
      post '/oauth/credential', params: text, headers: {
        'Authorization' => "DPoP #{token}", 'DPoP' => dpop_proof(proof_key, url, token: token),
        'Content-Type' => 'application/json'
      }
    end

    it 'enrolls the user once, and keeps the number', :aggregate_failures do
      2.times do
        ask
        expect(response).to have_gitlab_http_status(:ok)
      end

      expect(enrollments.sole).to have_attributes(
        state: 'active', number: /\A\h{32}\z/, replacement: false, latest_expires: Date.new(2027, 1, 31))
      expect(a_request(:post, service_url)
        .with(body: hash_including('enrollment' => enrollments.sole.number))).to have_been_made.twice
    end

    it 'keeps the number when the answer is lost', :aggregate_failures do
      stub_request(:post, service_url).to_timeout
      ask
      expect(response).to have_gitlab_http_status(:service_unavailable)
      expect(enrollments.sole.latest_expires).to be_nil

      number = enrollments.sole.number
      stub_service(200, credential: credential)
      ask
      expect(enrollments.sole).to have_attributes(number: number, latest_expires: Date.new(2027, 1, 31))
    end

    it 'gives no credential whose last day could not be saved' do
      stub_service(200, credential: credential.merge(expires: 'soon'))
      ask

      expect(response).to have_gitlab_http_status(:service_unavailable)
    end

    it 'takes a one-time value once, also after a refusal', :aggregate_failures do
      nonce = new_nonce
      user.block!
      ask(body(nonce))
      expect(json_response['unfurl_reason']).to eq('account_blocked')

      user.activate!
      ask(body(nonce))
      expect(json_response['error']).to eq('invalid_nonce')
    end

    it 'refuses a one-time value after 300 seconds' do
      nonce = new_nonce

      expect(Gitlab::Redis::SharedState.with { |redis| redis.ttl("oc:credential_nonce:#{nonce}") })
        .to be_between(1, 300)
    end

    it 'stops at the daily limit, without a call', :aggregate_failures do
      stub_application_setting(oc_credentials_daily_limit: 2)
      2.times { ask }
      expect(response).to have_gitlab_http_status(:ok)

      ask
      expect(response).to have_gitlab_http_status(:service_unavailable)
      expect(response.headers['Retry-After']).to eq('3600')
      expect(a_request(:post, service_url)).to have_been_made.twice
    end

    it 'does not count what the signing service did not give', :aggregate_failures do
      stub_application_setting(oc_credentials_daily_limit: 1)
      stub_request(:post, service_url).to_timeout
      3.times { ask }
      expect(response.headers['Retry-After']).to eq('600')

      stub_service(200, credential: credential)
      ask
      expect(response).to have_gitlab_http_status(:ok)
    end

    it 'limits the attempts too', :aggregate_failures do
      stub_request(:post, service_url).to_timeout
      31.times { ask }

      expect(response.headers['Retry-After']).to eq('3600')
      expect(a_request(:post, service_url)).to have_been_made.times(30)
    end

    it 'gives nothing when other requests used up the day meanwhile' do
      allow(Gitlab::ApplicationRateLimiter).to receive(:throttled?).and_call_original
      allow(Gitlab::ApplicationRateLimiter).to receive(:throttled?)
        .with(:oc_credential, scope: { user: user }).and_return(true)
      ask

      expect(response).to have_gitlab_http_status(:service_unavailable)
    end

    shared_cases['passed_on_errors'].each do |reason, (status, error)|
      it "answers #{status} when the signing service says #{reason}", :aggregate_failures do
        stub_service(409, error: reason)
        ask

        expect(response).to have_gitlab_http_status(status)
        expect(json_response['error'].to_s).to eq(error)
      end
    end

    it 'gives nothing when the enrollment ended meanwhile' do
      stub_request(:post, service_url).to_return do
        enrollments.delete_all
        { status: 200, body: { credential: credential }.to_json }
      end
      ask

      expect(response).to have_gitlab_http_status(:service_unavailable)
    end

    it 'refuses a one-time value that is not text' do
      payload = "{\"credential_configuration_id\":\"cloud.unfurl.account.v1\",\"nonce\":\"\xFF\"}"
      proof = ['{"alg":"none"}', payload].map { |part| Base64.urlsafe_encode64(part, padding: false) }.join('.')
      ask({ credential_configuration_id: 'cloud.unfurl.account.v1',
            proofs: { 'cloud.unfurl.bbs-commitment.v1': ["#{proof}."] } }.to_json)

      expect(response).to have_gitlab_http_status(:bad_request)
    end

    it 'refuses while an old enrollment is ending', :aggregate_failures do
      create(:oc_credential_enrollment, user: user, state: :ending)
      ask

      expect(json_response).to eq('error' => 'credential_request_denied', 'unfurl_reason' => 'other_wallet')
      expect(a_request(:post, service_url)).not_to have_been_made
    end

    it 'refuses the token with another key, on either curve', :aggregate_failures do
      %w[secp384r1 prime256v1].each do |curve|
        ask(proof_key: dpop_key(curve))
        expect(response).to have_gitlab_http_status(:unauthorized)
        expect(json_response['error']).to eq('invalid_token')
      end
    end

    it 'refuses tokens that are over', :aggregate_failures do
      token = OauthAccessToken.by_token('the-token')
      token.update_columns(revoked_at: Time.current)
      ask
      expect(json_response['error']).to eq('invalid_token')

      token.update_columns(revoked_at: nil, created_at: 3.hours.ago)
      ask
      expect(json_response['error']).to eq('invalid_token')
    end

    it 'refuses the token of another application, and one without a key', :aggregate_failures do
      other = create(:oauth_application, scopes: 'cloud.unfurl.credential', confidential: false)
      store_token('other-token', application: other, thumbprint: dpop_thumbprint(key))
      store_token('free-token')

      %w[other-token free-token].each do |token|
        ask(token: token)
        expect(response).to have_gitlab_http_status(:unauthorized)
        expect(json_response['error']).to eq('invalid_token')
      end
    end

    it 'refuses bodies that are not a request', :aggregate_failures do
      ['', '[]', 'null', '{', "{\"credential_configuration_id\":\"\xFF\"}", "{\"a\":\"#{'a' * 17.kilobytes}\"}"]
        .each do |text|
          ask(text)
          expect(response).to have_gitlab_http_status(:bad_request), text.first(40)
        end
    end

    it 'keeps the proof out of the log' do
      expect(ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
        .filter(proofs: { a: ['the-proof'] })).to eq(proofs: '[FILTERED]')
    end
  end

  describe 'the metadata' do
    it 'is the shared example' do
      get '/.well-known/openid-credential-issuer'

      expect(json_response).to eq(shared_cases['metadata'])
    end
  end

  describe 'the one-time value' do
    it 'is new each time, and not stored', :aggregate_failures do
      values = Array.new(2) do
        post '/oauth/credential_nonce'
        json_response.fetch('c_nonce')
      end

      expect(values.uniq.size).to eq(2)
      expect(values.map { |value| Base64.urlsafe_decode64(value).bytesize }).to eq([32, 32])
      expect(response.headers['Cache-Control']).to eq('no-store')
    end

    it 'is limited by address' do
      allow(Gitlab::ApplicationRateLimiter).to receive(:throttled_request?).and_return(true)
      post '/oauth/credential_nonce'

      expect(response).to have_gitlab_http_status(:too_many_requests)
    end
  end

  context 'when credentials are turned off' do
    let(:enabled) { false }

    it 'has none of the addresses', :aggregate_failures do
      get '/.well-known/openid-credential-issuer'
      expect(response).to have_gitlab_http_status(:not_found)

      %w[/oauth/credential_nonce /oauth/credential].each do |path|
        post path
        expect(response).to have_gitlab_http_status(:not_found)
      end
    end
  end
end
