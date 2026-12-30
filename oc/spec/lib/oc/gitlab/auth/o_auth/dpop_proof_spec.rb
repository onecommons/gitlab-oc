# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::Auth::OAuth::DpopProof, :clean_gitlab_redis_shared_state, :freeze_time,
  feature_category: :system_access do
  include OcDpopHelpers

  let_it_be(:key) { OpenSSL::PKey::EC.generate('secp384r1') }

  let(:url) { 'https://gitlab.example/oauth/token' }

  def verify(text, access_token: nil)
    request = ActionDispatch::TestRequest.create('REQUEST_METHOD' => 'POST', 'HTTP_DPOP' => text)

    described_class.new(request, url: url, access_token: access_token).verify
  end

  # @note Signed by hand, because the library refuses to sign with an algorithm of another curve
  def signed_proof(key, algorithm, jwk: {})
    jwk = JWT::JWK.new(key).export.slice(:crv, :kty, :x, :y).merge(jwk)
    parts = [{ typ: 'dpop+jwt', alg: algorithm, jwk: jwk },
      { jti: SecureRandom.hex, htm: 'POST', htu: url, iat: Time.current.to_i }]
    text = parts.map { |part| Base64.urlsafe_encode64(part.to_json, padding: false) }.join('.')
    digest = OpenSSL::Digest.digest(algorithm.sub('ES', 'SHA'), text)
    size = key.group.degree / 8
    signature = OpenSSL::ASN1.decode(key.dsa_sign_asn1(digest)).value
      .map { |number| number.value.to_s(2).rjust(size, "\0") }.join

    "#{text}.#{Base64.urlsafe_encode64(signature, padding: false)}"
  end

  it 'returns the thumbprint of the key, for both curves', :aggregate_failures do
    [dpop_key('secp384r1'), dpop_key('prime256v1')].each do |any|
      expect(verify(dpop_proof(any, url))).to eq(dpop_thumbprint(any))
    end
  end

  it 'accepts each curve only with its own algorithm', :aggregate_failures do
    p384 = dpop_key('secp384r1')
    p256 = dpop_key('prime256v1')

    expect(verify(signed_proof(p384, 'ES384'))).to eq(dpop_thumbprint(p384))
    expect(verify(signed_proof(p256, 'ES256'))).to eq(dpop_thumbprint(p256))
    expect(verify(signed_proof(p384, 'ES256'))).to be_nil
    expect(verify(signed_proof(p256, 'ES384'))).to be_nil
  end

  it 'refuses a key under the name of the other curve', :aggregate_failures do
    expect(verify(signed_proof(dpop_key('secp384r1'), 'ES256', jwk: { crv: 'P-256' }))).to be_nil
    expect(verify(signed_proof(dpop_key('prime256v1'), 'ES384', jwk: { crv: 'P-384' }))).to be_nil
  end

  it 'refuses other curves, also with their own right signature', :aggregate_failures do
    p521 = dpop_key('secp521r1')
    jwk = JWT::JWK.new(p521).export.slice(:crv, :kty, :x, :y)
    claims = { jti: 'a', htm: 'POST', htu: url, iat: Time.current.to_i }

    expect(verify(JWT.encode(claims, p521, 'ES512', typ: 'dpop+jwt', jwk: jwk))).to be_nil
    expect(verify(dpop_proof(key, url, header: { jwk: jwk.merge(crv: 'P-999') }))).to be_nil
  end

  it 'accepts a proof once', :aggregate_failures do
    proof = dpop_proof(key, url)

    expect(verify(proof)).to be_present
    expect(verify(proof)).to be_nil
  end

  it 'lets two keys use the same jti', :aggregate_failures do
    [key, dpop_key].each { |any| expect(verify(dpop_proof(any, url, claims: { jti: 'same' }))).to be_present }
  end

  it 'remembers a proof for as long as it could be accepted' do
    verify(dpop_proof(key, url, claims: { jti: 'same' }))

    redis_key = "oc:dpop:#{dpop_thumbprint(key)}:#{Digest::SHA256.hexdigest('same')}"
    ttl = Gitlab::Redis::SharedState.with { |redis| redis.ttl(redis_key) }
    expect(ttl).to be_within(5).of(600)
  end

  it 'does not use up a jti for a wrong proof', :aggregate_failures do
    expect(verify(dpop_proof(key, url, claims: { jti: 'same', htm: 'GET' }))).to be_nil
    expect(verify(dpop_proof(key, url, claims: { jti: 'same' }))).to be_present
  end

  it 'accepts the token whose hash it holds, and no other', :aggregate_failures do
    expect(verify(dpop_proof(key, url, token: 'one'), access_token: 'one')).to be_present
    expect(verify(dpop_proof(key, url, token: 'one'), access_token: 'two')).to be_nil
    expect(verify(dpop_proof(key, url), access_token: 'one')).to be_nil
  end

  it 'accepts proofs up to 300 seconds from now', :aggregate_failures do
    now = Time.current.to_i

    [-300, 300].each { |age| expect(verify(dpop_proof(key, url, claims: { iat: now + age }))).to be_present }
    [-301, 301].each { |age| expect(verify(dpop_proof(key, url, claims: { iat: now + age }))).to be_nil }
  end

  context 'with a wrong proof' do
    using RSpec::Parameterized::TableSyntax

    where(:problem, :header, :claims) do
      'another type'         | { typ: 'jwt' }         | {}
      'no key'               | { jwk: nil }           | {}
      'a key that is a text' | { jwk: 'key' }         | {}
      'an incomplete key'    | { jwk: { kty: 'EC' } } | {}
      'another method'       | {}                     | { htm: 'GET' }
      'another address'      | {}                     | { htu: 'https://gitlab.example/oauth/token/' }
      'no time'              | {}                     | { iat: nil }
      'a time as fraction'   | {}                     | { iat: Time.now.to_f }
      'no jti'               | {}                     | { jti: nil }
      'an empty jti'         | {}                     | { jti: '' }
      'a long jti'           | {}                     | { jti: 'a' * 129 }
      'a jti as number'      | {}                     | { jti: 1 }
    end

    with_them do
      it 'refuses it' do
        expect(verify(dpop_proof(key, url, header: header, claims: claims))).to be_nil
      end
    end

    it 'refuses a key with another member, for example a private one', :aggregate_failures do
      [true, false].each do |include_private|
        jwk = JWT::JWK.new(key).export(include_private: include_private)

        expect(verify(dpop_proof(key, url, header: { jwk: jwk }))).to be_nil
      end
    end

    it 'refuses a key whose members are not text', :aggregate_failures do
      jwk = JWT::JWK.new(key).export.slice(:crv, :kty, :x, :y)

      [1, true, ['a'], { a: 1 }].each do |value|
        expect(verify(dpop_proof(key, url, header: { jwk: jwk.merge(x: value) }))).to be_nil
      end
    end

    it 'refuses the signature of another key' do
      expect(verify(dpop_proof(dpop_key, url, header: { jwk: JWT::JWK.new(key).export.slice(:crv, :kty, :x, :y) })))
        .to be_nil
    end

    it 'refuses another algorithm, also with its own right signature', :aggregate_failures do
      rsa = OpenSSL::PKey::RSA.generate(2048)
      claims = { jti: 'a', htm: 'POST', htu: url, iat: Time.current.to_i }
      jwk = JWT::JWK.new(key).export.slice(:crv, :kty, :x, :y)

      expect(verify(JWT.encode(claims, rsa, 'RS256', typ: 'dpop+jwt', jwk: JWT::JWK.new(rsa).export))).to be_nil
      expect(verify(JWT.encode(claims, nil, 'none', typ: 'dpop+jwt', jwk: jwk))).to be_nil
      expect(verify(JWT.encode(claims, jwk[:x], 'HS256', typ: 'dpop+jwt', jwk: jwk))).to be_nil
    end

    it 'refuses text that is not one proof', :aggregate_failures do
      two = "#{dpop_proof(key, url)}, #{dpop_proof(key, url)}"

      [nil, '', 'a', 'a.b.c', 'W10.W10.', two, 'a' * 5000].each { |text| expect(verify(text)).to be_nil }
    end
  end
end
