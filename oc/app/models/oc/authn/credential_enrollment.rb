# frozen_string_literal: true

module OC
  module Authn
    # Ties a user to one wallet for anonymous credentials. The signing service knows only the number.
    class CredentialEnrollment < ::ApplicationRecord
      self.table_name = 'oc_credential_enrollments'

      REPLACEMENT_PERIOD = 365.days
      # Longer than a request to the signing service can take. It would sign for a number that
      # it had just called unknown.
      SETTLING_TIME = 1.minute

      belongs_to :user, class_name: '::User'
      belongs_to :organization, class_name: '::Organizations::Organization'

      enum :state, { active: 0, ending: 1, ended: 2 }

      # @note Deleting a user only empties user_id, so an active one without a user has to end too
      scope :to_end, -> do
        ending.where(updated_at: ..SETTLING_TIME.ago).or(active.where(user_id: nil))
      end
      scope :for_user, ->(user) { where(user_id: user) }
      scope :recent_replacements, -> { where(replacement: true, created_at: REPLACEMENT_PERIOD.ago..) }
      scope :not_ended, -> { where.not(state: :ended) }
      scope :of_deleted_users, -> { where(user_id: nil) }
      scope :in_organization, ->(organization) { where(organization_id: organization) }

      # Works once, because it holds the state
      generates_token_for(:disconnection, expires_in: 30.minutes) { state }

      # Whoever sees it beside a name can tell which credentials are whose
      self.filter_attributes += [:number]

      validates :number, presence: true, length: { is: 32 }, on: :create

      before_validation :set_number, on: :create

      class << self
        # @note The number is saved before the signing service sees it. If the answer is lost,
        #   the next try has to use the same one. Returns nil if the user has to wait.
        def for(user)
          enrollments = for_user(user)

          enrollments.active.first || start(user, enrollments)
        rescue ActiveRecord::RecordNotUnique
          enrollments.active.first
        end

        def next_to_end(limit)
          to_end.order(:id).limit(limit)
        end

        # @note Keeps each user's newest one, or the next would count as their first
        def delete_old
          newest = where.not(user_id: nil).group(:user_id).select('MAX(id)')

          ended.where(user_id: nil).delete_all
          ended.where(updated_at: ...REPLACEMENT_PERIOD.ago).where.not(id: newest).delete_all
        end

        # @note Doesn't look at enrollments that are ending: their day isn't known yet.
        #   Returns nil if replacements aren't allowed at all.
        def next_start_on(enrollments)
          return Time.current.utc.to_date unless enrollments.exists?

          allowed = ::Gitlab::CurrentSettings.oc_credentials_yearly_replacements
          return if allowed < 1

          last_day = enrollments.maximum(:delete_after)
          counted = enrollments.where(replacement: true).order(created_at: :desc).offset(allowed - 1).pick(:created_at)

          [
            Time.current.utc.to_date,
            last_day&.next_day,
            counted && (counted + REPLACEMENT_PERIOD).utc.to_date
          ].compact.max
        end

        private

        def start(user, enrollments)
          return if enrollments.ending.exists?

          next_start = next_start_on(enrollments)
          return if next_start.nil? || next_start > Time.current.utc.to_date

          create!(user: user, organization_id: user.organization_id, replacement: enrollments.exists?)
        end
      end

      # @note In one statement each, because two copies of a wallet can renew at the same time.
      #   Returns true for the first credential only, which is when the wallet is connected.
      def record_credential!(expires)
        rows = self.class.where(id: id)
        now = Time.current

        first = rows.where(latest_expires: nil)
          .update_all(latest_expires: expires, last_renewed_at: now, updated_at: now) == 1
        return true if first

        rows.update_all(
          ['latest_expires = GREATEST(latest_expires, ?), last_renewed_at = ?, updated_at = ?', expires, now, now]
        )
        false
      end

      # @note The signing service forgets the number after its last day, so it has no more use here.
      #   The row of a user stays, because it counts for the replacements in a year.
      def confirm_end!(last_day)
        with_lock do
          next destroy! if user_id.nil?

          # updated_at stays the time when the user ended it
          assign_attributes(state: :ended, delete_after: last_day, number: nil)
          save!(touch: false)
        end
      end

      def ended_at
        updated_at unless active?
      end

      private

      def set_number
        self.number ||= SecureRandom.hex(16)
      end
    end
  end
end
