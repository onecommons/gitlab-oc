# frozen_string_literal: true

module OC
  module Authn
    # Ties an access token, and the refresh token in the same row, to the key of the client
    class OauthDpopBinding < ::ApplicationRecord
      self.table_name = 'oc_oauth_dpop_bindings'

      belongs_to :oauth_access_token, class_name: '::OauthAccessToken', inverse_of: :oc_dpop_binding
      belongs_to :organization, class_name: '::Organizations::Organization'

      scope :for_active_tokens_of, ->(user_ids) do
        where(oauth_access_token_id: ::OauthAccessToken.where(resource_owner_id: user_ids, revoked_at: nil).select(:id))
      end

      validates :thumbprint, presence: true, length: { maximum: 43 }

      def self.bind!(token, thumbprint)
        create!(oauth_access_token: token, organization_id: token.organization_id, thumbprint: thumbprint)
      end

      def held_by?(key_thumbprint)
        key_thumbprint.present? && ActiveSupport::SecurityUtils.secure_compare(thumbprint, key_thumbprint)
      end
    end
  end
end
