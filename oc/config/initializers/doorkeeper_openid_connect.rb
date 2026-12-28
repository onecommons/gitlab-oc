# frozen_string_literal: true

# What a pairwise application is told. Neither calls super, which loads the user's name
# and groups: the time that takes could tell users apart. Listing every claim also keeps
# out the ones that the gem or upstream adds.

Doorkeeper::OpenidConnect::IdToken.prepend(
  Module.new do
    def claims
      pairwise = @access_token.oc_pairwise_application
      return super unless pairwise

      { iss: issuer, sub: pairwise.subject_for(@resource_owner), aud: audience,
        exp: expiration, iat: issued_at, nonce: nonce }
    end
  end
)

Doorkeeper::OpenidConnect::UserInfo.prepend(
  Module.new do
    def claims
      # A token from the IAM service has another class
      pairwise = (@access_token.is_a?(OauthAccessToken) ? @access_token : application)&.oc_pairwise_application
      return super unless pairwise

      { sub: pairwise.subject_for(resource_owner) }
    end
  end
)
