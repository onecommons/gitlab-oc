# frozen_string_literal: true

module OC
  module Environments
    # What a deployed machine needs to start its application, for the machine to fetch, so
    # that it isn't in the cloud provider's user data. See oc/doc/integration/machine_environments.md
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
      MAX_PER_PROJECT = 1_000

      belongs_to :project, class_name: '::Project'

      encrypts :content
      # rubocop:disable Gitlab/TokenWithoutRoutable, Gitlab/TokenWithoutPrefix -- one cell only, and the machine makes the credential
      add_authentication_token_field :enrollment_token, encrypted: :required,
        format_with_prefix: :enrollment_token_prefix
      add_authentication_token_field :credential, digest: true
      # rubocop:enable Gitlab/TokenWithoutRoutable, Gitlab/TokenWithoutPrefix

      validates :name, presence: true, length: { maximum: 255 }, format: { with: NAME_FORMAT },
        uniqueness: { scope: :project_id }
      validates :version, presence: true
      validates :content, exclusion: { in: [nil], message: :blank }, bytesize: { maximum: -> { MAX_CONTENT_SIZE } }

      validate :project_has_room, on: :create

      # @note A machine that lost the answer can go on: its credential works
      def self.enroll(token, credential)
        return if token.blank? || !CREDENTIAL_FORMAT.match?(credential)

        found = find_by_enrollment_token(token)
        found&.with_lock { found if found.enroll(token, credential) }
      rescue ActiveRecord::RecordNotUnique
        # The credential is used for another environment
        nil
      end

      def self.for_credential(credential)
        found = find_by_credential(credential) if credential.present?
        found if found&.available?
      end

      # @note The same token until a machine uses it: a machine can still be starting with the one
      #   from an earlier deployment. An enrolled machine keeps its access until another enrolls.
      def issue_enrollment_token!
        with_lock do
          ensure_enrollment_token
          update!(enrollment_token_expires_at: ENROLLMENT_TOKEN_LIFETIME.from_now)
        end
        enrollment_token
      end

      def enroll(token, credential)
        return false unless available? && enrollment_token_expires_at&.future?
        # Used or replaced since it was looked up
        return false unless enrollment_token_encrypted? && token == enrollment_token

        set_credential(credential)
        update!(enrolled_at: Time.current, enrollment_token_encrypted: nil, enrollment_token_expires_at: nil)
      end

      def available?
        !project.pending_delete? && !project.deletion_in_progress_or_scheduled_in_hierarchy_chain?
      end

      # @note The version is random, and new even if the content isn't, because users can read it:
      #   a digest would let them test guesses of a password
      def publish(content)
        update(content: content, version: SecureRandom.uuid)
      end

      private

      def project_has_room
        return if self.class.where(project_id: project_id).limit(MAX_PER_PROJECT).count < MAX_PER_PROJECT

        errors.add(:base, "The project has the maximum of #{MAX_PER_PROJECT} machine environments")
      end

      def enrollment_token_prefix
        ENROLLMENT_TOKEN_PREFIX
      end
    end
  end
end
