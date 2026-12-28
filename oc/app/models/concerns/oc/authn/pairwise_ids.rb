# frozen_string_literal: true

module OC
  module Authn
    # The part of an OAuth application that decides whether it is pairwise, and
    # keeps out everything that would reveal a user to one that is.
    module PairwiseIds
      extend ActiveSupport::Concern

      included do
        has_one :oc_pairwise_application, class_name: 'OC::Authn::OauthPairwiseApplication',
          foreign_key: :oauth_application_id, inverse_of: :oauth_application, autosave: true

        # Posted by the form that creates an application: whether it is pairwise,
        # and the id of an application whose user IDs it shares.
        attr_accessor :oc_pairwise_ids, :oc_pairwise_ids_from

        before_validation :oc_build_pairwise_application, on: :create

        # A token request that was under way can leave tokens behind. They are refused anyway.
        after_commit :oc_delete_leftover_tokens, on: :destroy

        validate :oc_validate_pairwise_choice
        validate :oc_validate_pairwise_settings, if: :oc_pairwise?
      end

      def self.source_not_found_message
        s_('OAuthApplication|The application to share user IDs with was not found.')
      end

      # @note Off until every server runs this version: an earlier one answers a private
      #   application's token request with the user's real identity.
      def self.available?
        ::Feature.enabled?(:oc_pairwise_oauth_applications, :instance, type: :ops)
      end

      def oc_pairwise?
        oc_pairwise_application.present?
      end

      # @note Nil when nothing is lost: another application keeps the IDs, or there are none
      def oc_destroy_warning
        return if !oc_pairwise? || oc_pairwise_application.applications_sharing_ids.exists?

        s_('OAuthApplication|The private user IDs of this application will be lost, and cannot be recovered. ' \
          'To keep them, first create an application that uses the same user IDs.')
      end

      private

      def oc_delete_leftover_tokens
        ::OauthAccessToken.where(application_id: id).delete_all
        ::OauthAccessGrant.where(application_id: id).delete_all
      end

      def oc_pairwise_requested?
        ::Gitlab::Utils.to_boolean(oc_pairwise_ids, default: false)
      end

      def oc_build_pairwise_application
        return if !oc_pairwise_requested? || oc_pairwise?

        build_oc_pairwise_application
        return if oc_pairwise_ids_from.blank?

        source = oc_pairwise_source
        oc_pairwise_application.join_sector_of(source.oc_pairwise_application) if source
      end

      def oc_pairwise_source
        OauthPairwiseApplication.applications_of(owner).find_by_id(oc_pairwise_ids_from)
      end

      def oc_validate_pairwise_choice
        if new_record? && oc_pairwise? && oc_pairwise_ids_from.present? && oc_pairwise_source.nil?
          errors.add(:base, PairwiseIds.source_not_found_message)
        end

        if new_record? && oc_pairwise? && !PairwiseIds.available?
          errors.add(:base, s_('OAuthApplication|Private user IDs are not available.'))
        end

        return if new_record? || oc_pairwise_ids.nil? || oc_pairwise_requested? == oc_pairwise?

        errors.add(:base, s_('OAuthApplication|Private user IDs can only be chosen when an application is created.'))
      end

      def oc_validate_pairwise_settings
        oc_pairwise_problems.each { |message| errors.add(:base, message) }
      end

      def oc_pairwise_problems
        hosts = oc_redirect_hosts(redirect_uri)

        {
          s_('OAuthApplication|An application with private user IDs must be confidential.') => !confidential?,
          s_('OAuthApplication|An application with private user IDs must have the openid scope and no other.') =>
            scopes.to_a != [OauthPairwiseApplication::SCOPE] || granular?,
          s_('OAuthApplication|An application with private user IDs cannot be trusted or register itself.') =>
            trusted? || dynamic? || cimd?,
          s_('OAuthApplication|An application with private user IDs cannot use the device authorization grant.') =>
            device_code_enabled?,
          s_('OAuthApplication|An application with private user IDs cannot have rules for who can sign in.') =>
            oc_access_policy&.rules.present?,
          s_('OAuthApplication|The redirect URIs must all use HTTPS and the same host.') =>
            hosts.size != 1 || hosts.include?(nil),
          s_('OAuthApplication|The owner and the redirect host cannot change.') =>
            persisted? && (owner_id_changed? || owner_type_changed? || hosts != oc_redirect_hosts(redirect_uri_was))
        }.select { |_, problem| problem }.keys
      end

      # @note Nil stands for a URI that is not HTTPS
      def oc_redirect_hosts(uris)
        uris.to_s.split.map do |uri|
          parsed = URI.parse(uri)
          parsed.host.downcase if parsed.is_a?(URI::HTTPS) && parsed.host
        rescue URI::InvalidURIError
          nil
        end.uniq
      end
    end
  end
end
