# frozen_string_literal: true

module OC
  module Oauth
    module AuthorizationsController
      extend ActiveSupport::Concern

      prepended do
        # Before the action, so that neither a trusted application nor a
        # remembered consent skips it.
        before_action :oc_enforce_access_policy, only: [:new, :create] # rubocop:disable Rails/LexicallyScopedActionFilter -- upstream's actions
      end

      private

      def oc_enforce_access_policy
        return unless pre_auth.authorizable?
        return if ::OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(pre_auth.client.application, current_user)

        denial = authorization.deny
        return redirect_or_render(denial) if oc_consent_known? || !denial.redirectable?

        # Users who meet the rules stop at the consent page. Sending the others straight
        # back would tell any site that links here which of the two a visitor is.
        render 'doorkeeper/authorizations/oc_denied',
          locals: { application_name: pre_auth.client.name, redirect_uri: denial.redirect_uri }
      end

      def oc_consent_known?
        application = pre_auth.client.application

        application.trusted? || ::OauthAccessToken.authorized_tokens_for(application.id, current_user).exists?
      end
    end
  end
end
