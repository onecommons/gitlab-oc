# frozen_string_literal: true

module OcDpopHelpers
  def dpop_key(curve = 'secp384r1')
    OpenSSL::PKey::EC.generate(curve)
  end

  def dpop_thumbprint(key)
    JWT::JWK::Thumbprint.new(JWT::JWK.new(key)).generate
  end

  # @note The hashes change single members, and nil leaves one out
  def dpop_proof(key, url, token: nil, header: {}, claims: {})
    jwk = JWT::JWK.new(key).export.slice(:crv, :kty, :x, :y)
    claims = { jti: SecureRandom.hex, htm: 'POST', htu: url, iat: Time.current.to_i }.merge(claims)
    claims[:ath] ||= Base64.urlsafe_encode64(Digest::SHA256.digest(token), padding: false) if token

    algorithm = { 'P-384' => 'ES384', 'P-256' => 'ES256' }.fetch(jwk[:crv])

    JWT.encode(claims.compact, key, algorithm, { typ: 'dpop+jwt', jwk: jwk }.merge(header).compact)
  end
end
