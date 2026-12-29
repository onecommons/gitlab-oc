# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      # Lets a project or group access token ask OC::API::AccessCheck about users
      ACCESS_CHECK_SCOPE = :oc_access_check

      # No `override` here, deliberately. Upstream prepends this module twice --
      # once inside `class << self` (lib/gitlab/auth.rb:115) and once at the
      # bottom of the file -- so it lands in both ancestries while the method
      # exists only on the singleton. Override.verify! checks the module side,
      # finds no instance method and raises, which is what `rake
      # lint:static_verification` reports. The spec beside this calls the method
      # for real, so a rename upstream still fails loudly.
      #
      # An Unfurl deployment runs as a CI job and commits its results back to
      # the repository, so its job token needs to push. Upstream grants
      # build_push_code, which is not the same ability.
      def build_authentication_abilities
        super + [:push_code]
      end

      def all_available_scopes
        super + [ACCESS_CHECK_SCOPE]
      end

      def resource_bot_scopes
        super + [ACCESS_CHECK_SCOPE]
      end

      # OAuth applications cannot ask for the first. Upstream derives these from all_available_scopes.
      # Only OAuth applications can ask for the second.
      def optional_scopes
        super - [ACCESS_CHECK_SCOPE] + [::OC::Gitlab::Auth::OAuth::Wallet::SCOPE.to_sym]
      end

      # Git over HTTP. Messages about the account, such as the one about the Terms of
      # Service, name the user before any scope is checked.
      def valid_oauth_token?(token)
        super && !(token.is_a?(::OauthAccessToken) && token.oc_hides_user?)
      end
    end
  end
end
