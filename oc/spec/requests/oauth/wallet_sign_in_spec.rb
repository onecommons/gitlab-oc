# frozen_string_literal: true

require 'spec_helper'

# How a wallet for anonymous credentials gets and renews its token
RSpec.describe 'Signing in with a wallet', :clean_gitlab_redis_shared_state, feature_category: :system_access do
  include ApiHelpers
  include OcDpopHelpers

  cases = Gitlab::Json.safe_parse(File.read(File.expand_path('../../fixtures/oauth/credential_cases.json', __dir__)))
    .fetch('token_requests')

  let_it_be_with_reload(:user) { create(:user, created_at: 1.month.ago) }
  let_it_be(:key) { OpenSSL::PKey::EC.generate('secp384r1') }
  let_it_be_with_reload(:wallet) do
    create(:oauth_application, owner: nil, name: 'Wallet', scopes: 'cloud.unfurl.credential', confidential: false,
      redirect_uri: 'http://127.0.0.1/callback')
  end

  let(:verifier) { 'v' * 43 }
  let(:challenge) { Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) }
  let(:token_url) { "#{Gitlab.config.gitlab.url}/oauth/token" }
  let(:callback) { 'http://127.0.0.1:49152/callback' }
  let(:enabled) { true }

  before do
    stub_application_setting(oc_credentials_enabled: enabled, oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'http://127.0.0.1:8791')
  end

  def authorize(**params)
    sign_in(user)
    post oauth_authorization_path, params: {
      client_id: wallet.uid, redirect_uri: callback, response_type: 'code', scope: 'cloud.unfurl.credential',
      state: 'the-state', code_challenge: challenge, code_challenge_method: 'S256', **params
    }
  end

  def new_code
    authorize
    Rack::Utils.parse_query(URI(response.location).query).fetch('code')
  end

  def token_request(params, proof)
    post oauth_token_path, params: { client_id: wallet.uid, **params }, headers: { 'DPoP' => proof }.compact
  end

  def redeem(code, proof: dpop_proof(key, token_url))
    token_request({ grant_type: 'authorization_code', code: code, redirect_uri: callback, code_verifier: verifier },
      proof)
  end

  def refresh(refresh_token, proof: dpop_proof(key, token_url))
    token_request({ grant_type: 'refresh_token', refresh_token: refresh_token }, proof)
  end

  def tokens
    redeem(new_code)
    expect(response).to have_gitlab_http_status(:ok)
    json_response
  end

  describe 'the shared cases' do
    before do
      stub_config_setting(url: 'https://unfurl.example')
      travel_to(Time.at(cases['now']).utc)
    end

    cases['cases'].each do |entry|
      it entry['name'], :aggregate_failures do
        proof = entry['dpop'].presence

        if entry['grant_type'] == 'refresh_token'
          token = create(:oauth_access_token, application: wallet, resource_owner: user, use_refresh_token: true,
            scopes: 'cloud.unfurl.credential')
          OC::Authn::OauthDpopBinding.bind!(token, entry['refresh_token_jkt'])
          refresh(token.plaintext_refresh_token, proof: proof)
        else
          redeem(new_code, proof: proof)
        end

        expect(response).to have_gitlab_http_status(entry['status'])
        expect(json_response['error'].to_s).to eq(entry['error'])
        expect(json_response['token_type']).to eq(entry['status'] == 200 ? 'DPoP' : nil)
      end
    end
  end

  it 'ties the tokens to the key of the wallet', :aggregate_failures do
    first = tokens
    token = OauthAccessToken.by_token(first['access_token'])
    expect(token.oc_dpop_binding).to have_attributes(
      thumbprint: dpop_thumbprint(key), organization_id: token.organization_id)

    refresh(first['refresh_token'])
    second = OauthAccessToken.by_token(json_response['access_token'])
    expect(second.oc_dpop_binding.thumbprint).to eq(dpop_thumbprint(key))
    expect(token.reload).to be_revoked

    refresh(first['refresh_token'])
    expect(json_response['error']).to eq('invalid_grant')
  end

  it 'tells the user when a connected wallet signs in again, but not when it renews', :aggregate_failures do
    expect { tokens }.not_to have_enqueued_mail

    enrollment = create(:oc_credential_enrollment, user: user, latest_expires: Date.current.end_of_month)
    refresh_token = nil
    expect { refresh_token = tokens['refresh_token'] }
      .to have_enqueued_mail(Notify, :oc_wallet_signed_in_again_email).with(enrollment, anything).once

    expect { refresh(refresh_token) }.not_to have_enqueued_mail
    expect { redeem('wrong') }.not_to have_enqueued_mail
  end

  it 'keeps the refresh token when another key asks', :aggregate_failures do
    refresh_token = tokens['refresh_token']

    %w[secp384r1 prime256v1].each do |curve|
      refresh(refresh_token, proof: dpop_proof(dpop_key(curve), token_url))
      expect(json_response['error']).to eq('invalid_grant')
    end

    refresh(refresh_token)
    expect(response).to have_gitlab_http_status(:ok)
  end

  it 'keeps the code when the proof is wrong', :aggregate_failures do
    code = new_code

    redeem(code, proof: dpop_proof(key, 'https://other.example/oauth/token'))
    expect(json_response['error']).to eq('invalid_dpop_proof')

    redeem(code)
    expect(response).to have_gitlab_http_status(:ok)
  end

  it 'keeps the code and the refresh token when the key cannot be stored', :aggregate_failures do
    code = new_code
    allow(OC::Authn::OauthDpopBinding).to receive(:bind!).and_raise(ActiveRecord::StatementInvalid)
    expect { redeem(code) }.to raise_error(ActiveRecord::StatementInvalid).and not_change { OauthAccessToken.count }

    allow(OC::Authn::OauthDpopBinding).to receive(:bind!).and_call_original
    redeem(code)
    refresh_token = json_response.fetch('refresh_token')

    allow(OC::Authn::OauthDpopBinding).to receive(:bind!).and_raise(ActiveRecord::StatementInvalid)
    expect { refresh(refresh_token) }.to raise_error(ActiveRecord::StatementInvalid)

    allow(OC::Authn::OauthDpopBinding).to receive(:bind!).and_call_original
    refresh(refresh_token)
    expect(response).to have_gitlab_http_status(:ok)
  end

  it 'accepts a proof once', :aggregate_failures do
    proof = dpop_proof(key, token_url)
    redeem(new_code, proof: proof)
    expect(response).to have_gitlab_http_status(:ok)

    redeem(new_code, proof: proof)
    expect(json_response['error']).to eq('invalid_dpop_proof')
  end

  it 'finds the wallet by its code when the request names another application' do
    other = create(:oauth_application, confidential: false)
    code = new_code

    post oauth_token_path, params: { grant_type: 'authorization_code', client_id: other.uid, code: code,
                                     redirect_uri: callback, code_verifier: verifier }

    expect(json_response['error']).to eq('invalid_dpop_proof')
  end

  it 'leaves the first copy of a wallet signed in when a second one signs in', :aggregate_failures do
    first = tokens['refresh_token']
    tokens

    refresh(first)
    expect(response).to have_gitlab_http_status(:ok)
  end

  it 'has no other way to get a token' do
    token_request({ grant_type: 'client_credentials', scope: 'cloud.unfurl.credential' }, dpop_proof(key, token_url))

    expect(json_response['error']).to eq('unauthorized_client')
  end

  # Doorkeeper would then keep the old refresh token alive until the new one is used
  it 'relies on refresh tokens ending at their first use' do
    expect(OauthAccessToken.column_names).not_to include('previous_refresh_token')
  end

  describe 'the token as a bearer token' do
    it 'is refused everywhere', :aggregate_failures do
      token = tokens['access_token']
      reset! # drops the browser session, which would sign the user in by itself

      %w[/api/v4/user /api/v4/projects /api/v4/version /oauth/userinfo /oauth/token/info].each do |path|
        get path, headers: { 'Authorization' => "Bearer #{token}" }

        expect(response.status).to be_in([401, 403]), "#{path} answered #{response.status}"
        expect(response.body).not_to include(user.username)
      end

      post '/api/graphql', params: { query: '{ currentUser { username } }' },
        headers: { 'Authorization' => "Bearer #{token}" }
      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(response.body).not_to include(user.username)
    end
  end

  describe 'the token as a bearer token of a user with a message' do
    it 'says nothing about the user', :aggregate_failures do
      token = tokens['access_token']
      reset!
      headers = { 'Authorization' => "Bearer #{token}" }
      create(:term)
      stub_application_setting(enforce_terms: true)

      get '/api/v4/user', headers: headers
      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(response.body).not_to include(user.username)

      answer = response.body
      user.block!
      get '/api/v4/user', headers: headers
      expect(response.body).to eq(answer)

      # Also used for ActionCable and events
      expect { Gitlab::Auth::OauthAccessTokenFinder.find!(token) }.to raise_error(Gitlab::Auth::TokenNotFoundError)
    end
  end

  describe 'the authorize page' do
    it 'requires a challenge with S256', :aggregate_failures do
      [{ code_challenge: nil }, { code_challenge: verifier, code_challenge_method: 'plain' },
        { code_challenge_method: nil }].each do |params|
        expect { authorize(**params) }.not_to change { OauthAccessGrant.count }
        expect(response.location.to_s).not_to include('code=')
      end
    end

    it 'appears at every sign-in' do
      tokens
      get oauth_authorization_path, params: {
        client_id: wallet.uid, redirect_uri: callback, response_type: 'code', scope: 'cloud.unfurl.credential',
        code_challenge: challenge, code_challenge_method: 'S256'
      }

      expect(response.body).to include('data-testid="authorization-button"')
    end
  end

  describe 'an application that is not fit for wallets' do
    using RSpec::Parameterized::TableSyntax

    where(:problem, :attributes) do
      'trusted'              | { trusted: true }
      'confidential'         | { confidential: true }
      'device authorization' | { device_code_enabled: true }
      'another scope'        | { scopes: 'cloud.unfurl.credential read_user' }
      'an owner'             | { owner: ref(:user) }
    end

    with_them do
      it 'gets no code and no token', :aggregate_failures do
        refresh_token = tokens['refresh_token']
        wallet.update!(attributes)

        expect { authorize }.not_to change { OauthAccessGrant.count }
        refresh(refresh_token)
        expect(json_response['error']).to eq('unauthorized_client')
      end
    end
  end

  context 'when credentials are turned off' do
    let(:enabled) { false }

    it 'gives no code' do
      expect { authorize }.not_to change { OauthAccessGrant.count }
    end

    it 'gives no token, instead of an ordinary one', :aggregate_failures do
      grant = create(:oauth_access_grant, application: wallet, resource_owner_id: user.id, redirect_uri: callback,
        scopes: 'cloud.unfurl.credential')

      expect { redeem(grant.plaintext_token) }.not_to change { OauthAccessToken.count }
      expect(json_response['error']).to eq('unauthorized_client')
    end
  end

  describe 'another application' do
    let_it_be(:other) do
      create(:oauth_application, scopes: 'read_user', confidential: false, redirect_uri: 'https://app.example/callback')
    end

    it 'gets an ordinary token, with or without a proof', :aggregate_failures do
      [nil, dpop_proof(key, token_url), 'nonsense'].each do |proof|
        grant = create(:oauth_access_grant, application: other, resource_owner_id: user.id, scopes: 'read_user',
          redirect_uri: other.redirect_uri)
        post oauth_token_path, headers: { 'DPoP' => proof }.compact, params: {
          grant_type: 'authorization_code', client_id: other.uid, code: grant.plaintext_token,
          redirect_uri: other.redirect_uri
        }
        expect(json_response['token_type']).to eq('Bearer')

        post oauth_token_path, params: { grant_type: 'refresh_token', client_id: other.uid,
                                         refresh_token: json_response['refresh_token'] }
        expect(json_response['token_type']).to eq('Bearer')

        get '/api/v4/user', headers: { 'Authorization' => "Bearer #{json_response['access_token']}" }
        expect(json_response['username']).to eq(user.username)
      end

      expect(OC::Authn::OauthDpopBinding.count).to eq(0)
    end
  end

  describe 'the metadata of the sign-in server' do
    subject(:metadata) do
      get '/.well-known/oauth-authorization-server'
      json_response
    end

    it 'says that tokens are tied to a key', :aggregate_failures do
      expect(metadata['dpop_signing_alg_values_supported']).to eq(%w[ES384 ES256])
      expect(metadata['scopes_supported']).to include('cloud.unfurl.credential')
    end

    context 'when credentials are turned off' do
      let(:enabled) { false }

      it 'does not mention them', :aggregate_failures do
        expect(metadata).not_to have_key('dpop_signing_alg_values_supported')
        expect(metadata['scopes_supported']).not_to include('cloud.unfurl.credential')
      end
    end
  end

  describe 'the IAM service' do
    it 'never gets the application or its tokens', :aggregate_failures do
      stub_feature_flags(proxy_oauth_requests_to_iam_service: true)
      token = OauthAccessToken.by_token(tokens['access_token'])
      ordinary = create(:oauth_access_token, resource_owner: user, use_refresh_token: true)

      expect(wallet).not_to be_iam_routing_enabled
      expect(ordinary.application).to be_iam_routing_enabled
      expect(token).not_to be_iam_replication_needed
      expect(ordinary).to be_iam_replication_needed
      expect(Authn::IamReplication::OauthAccessTokenReplicator.reconciliation_scope).to contain_exactly(ordinary)
    end
  end
end
