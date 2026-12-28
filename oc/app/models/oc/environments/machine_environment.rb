# frozen_string_literal: true

module OC
  module Environments
    # What a deployed machine needs to start its application, for the machine to fetch, so
    # that it isn't in the cloud provider's user data. See oc/doc/api/machine_environments.md
    #
    # The enrollment token is in the user data, so it is short-lived and works for one machine:
    # the first one to use it registers a credential that it made and never shows to anyone else.
    class MachineEnvironment < ApplicationRecord
      include TokenAuthenticatable

      self.table_name = 'oc_machine_environments'

      ENROLLMENT_TOKEN_LIFETIME = 1.hour
      ENROLLMENT_TOKEN_PREFIX = 'ocmet-'
      NAME_FORMAT = /\A[a-zA-Z0-9_][a-zA-Z0-9_.-]*\z/
      CREDENTIAL_FORMAT = /\A[a-zA-Z0-9_-]{43,128}\z/
      MAX_CONTENT_SIZE = 256.kilobytes

      belongs_to :project, class_name: '::Project'

      encrypts :content
      # rubocop:disable Gitlab/TokenWithoutRoutable, Gitlab/TokenWithoutPrefix -- one cell only, and the machine makes the credential
      add_authentication_token_field :enrollment_token, digest: true,
        format_with_prefix: :enrollment_token_prefix
      add_authentication_token_field :credential, digest: true
      # rubocop:enable Gitlab/TokenWithoutRoutable, Gitlab/TokenWithoutPrefix

      validates :name, presence: true, length: { maximum: 255 }, format: { with: NAME_FORMAT },
        uniqueness: { scope: :project_id }
      validates :version, presence: true
      validates :content, exclusion: { in: [nil], message: :blank }, bytesize: { maximum: -> { MAX_CONTENT_SIZE } }

      # @note A machine that lost the answer can repeat its request with the same credential
      def self.enroll(token, credential)
        return if token.blank? || !CREDENTIAL_FORMAT.match?(credential)

        found = find_by_enrollment_token(token)
        found&.with_lock { found if found.enroll(token, credential) }
      end

      def self.for_credential(credential)
        found = find_by_credential(credential) if credential.present?
        found unless found&.project&.pending_delete?
      end

      # @note An enrolled machine keeps its access until another one takes its place
      def issue_enrollment_token!
        rewrite_enrollment_token
        update!(enrollment_token_expires_at: ENROLLMENT_TOKEN_LIFETIME.from_now, enrolled_at: nil)
        enrollment_token
      end

      def enroll(token, credential)
        return false if project.pending_delete? || !enrollment_token_expires_at&.future?
        # Replaced since it was looked up
        return false unless digest_of?(enrollment_token_digest, token)
        return digest_of?(credential_digest, credential) if enrolled_at

        set_credential(credential)
        update!(enrolled_at: Time.current)
      end

      # @note The version is random, and new even if the content isn't, because users can read it:
      #   a digest would let them test guesses of a password
      def publish(content)
        update(content: content, version: SecureRandom.uuid)
      end

      private

      # @note Several, because the key for digests can have been rotated
      def digest_of?(digest, token)
        ::Gitlab::CryptoHelper.sha256_candidates(token).include?(digest)
      end

      def enrollment_token_prefix
        ENROLLMENT_TOKEN_PREFIX
      end
    end
  end
end
