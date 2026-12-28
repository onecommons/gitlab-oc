# frozen_string_literal: true

# Applies OAuth application access policies to the token endpoints. The modules
# are defined here because an initializer may not reference reloadable constants.

Doorkeeper::OAuth::Authorization::Token.singleton_class.prepend(
  Module.new do
    # @note The instance setting stays the maximum
    def access_token_expires_in(configuration, context)
      client = context.client
      application = client.respond_to?(:application) ? client.application : client

      [super, application&.oc_access_policy&.access_token_ttl].compact.min
    end
  end
)

Doorkeeper::OAuth::AuthorizationCodeRequest.class_eval do
  # After upstream's, so that only the code's own application may cause a revocation
  validate :oc_access_policy, error: Doorkeeper::Errors::InvalidGrant
  validate :oc_pairwise_user, error: Doorkeeper::Errors::InvalidGrant

  prepend(
    Module.new do
      # @note Revokes after the request has failed, outside the validation and any transaction
      def authorize
        super.tap do
          OC::Gitlab::Auth::OAuth::AccessPolicy.revoke!(grant.application, oc_grant_user) if @oc_access_denied
        end
      end

      private

      def validate_oc_access_policy
        @oc_access_denied = !OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(grant.application, oc_grant_user)

        !@oc_access_denied
      end

      # @note There is no private ID for a user who can't sign in. A refresh doesn't check
      #   PairwiseSignIn: failing would tell the application about the user's account.
      def validate_oc_pairwise_user
        return true unless grant.application&.oc_pairwise?

        !!oc_grant_user&.active? && OC::Gitlab::Auth::OAuth::PairwiseSignIn.allowed?(oc_grant_user)
      end

      def oc_grant_user
        @oc_grant_user ||= User.find_by_id(grant.resource_owner_id)
      end
    end
  )
end

Doorkeeper::OAuth::RefreshTokenRequest.class_eval do
  validate :oc_access_policy, error: Doorkeeper::Errors::InvalidGrant
  validate :oc_pairwise_user, error: Doorkeeper::Errors::InvalidGrant

  prepend(
    Module.new do
      # @note Revokes after the request has failed, outside the validation and any transaction
      def authorize
        super.tap do
          if @oc_access_denied
            OC::Gitlab::Auth::OAuth::AccessPolicy.revoke!(refresh_token.application, refresh_token.resource_owner)
          end
        end
      end

      private

      def validate_oc_access_policy
        @oc_access_denied = !OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(
          refresh_token.application, refresh_token.resource_owner)

        !@oc_access_denied
      end

      def validate_oc_pairwise_user
        !refresh_token.application&.oc_pairwise? || !!refresh_token.resource_owner&.active?
      end

      # @note Doorkeeper copies the lifetime of the token being refreshed, so a
      #   changed access_token_ttl would never reach a session that keeps refreshing.
      def create_access_token
        return super unless refresh_token.application&.oc_access_policy

        context = Doorkeeper::OAuth::Authorization::Token.build_context(
          refresh_token.application, grant_type, scopes, refresh_token.resource_owner)
        refresh_token.expires_in =
          Doorkeeper::OAuth::Authorization::Token.access_token_expires_in(Doorkeeper.config, context)

        super
      ensure
        refresh_token.restore_attributes(['expires_in'])
      end
    end
  )
end

Doorkeeper::DeviceAuthorizationGrant::OAuth::DeviceCodeRequest.class_eval do
  validate :oc_access_policy, error: :access_denied

  prepend(
    Module.new do
      def authorize
        super.tap do
          if @oc_access_denied
            OC::Gitlab::Auth::OAuth::AccessPolicy.revoke!(device_grant.application, oc_device_grant_user)
            device_grant.destroy!
          end
        end
      end

      private

      def validate_oc_access_policy
        # Nobody has entered the code yet: the device is told authorization_pending
        return true if device_grant.resource_owner_id.nil? || device_grant.expired?

        @oc_access_denied = !OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(
          device_grant.application, oc_device_grant_user)

        !@oc_access_denied
      end

      def oc_device_grant_user
        @oc_device_grant_user ||= User.find_by_id(device_grant.resource_owner_id)
      end
    end
  )
end

Doorkeeper::OAuth::TokenIntrospection.prepend(
  Module.new do
    private

    # @note super first: only the token's own application may cause a revocation
    def active?
      return false unless super
      return true if token.resource_owner_id.nil?
      return true if OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(token.application, token.resource_owner)

      OC::Gitlab::Auth::OAuth::AccessPolicy.revoke!(token.application, token.resource_owner)
      false
    end
  end
)
