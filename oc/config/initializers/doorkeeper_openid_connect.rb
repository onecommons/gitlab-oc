# frozen_string_literal: true

# Cuts what a pairwise application is told down to a private user ID. This filters
# the finished claims, because the gem adds some, such as auth_time, after the
# configured ones. An allow-list, so that claims upstream adds stay out.

Doorkeeper::OpenidConnect::IdToken.prepend(
  Module.new do
    def claims
      pairwise = @access_token.oc_pairwise_application
      return super unless pairwise

      super.slice(*OC::Authn::OauthPairwiseApplication::ID_TOKEN_CLAIMS)
        .merge(sub: pairwise.subject_for(@resource_owner))
    end
  end
)

Doorkeeper::OpenidConnect::UserInfo.prepend(
  Module.new do
    def claims
      # A token from the IAM service has another class
      pairwise = (@access_token.is_a?(OauthAccessToken) ? @access_token : application)&.oc_pairwise_application
      return super unless pairwise

      super.slice(*OC::Authn::OauthPairwiseApplication::USERINFO_CLAIMS)
        .merge(sub: pairwise.subject_for(resource_owner))
    end
  end
)
