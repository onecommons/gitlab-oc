# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # The instance's rules for who can sign in to an application with private user IDs
        class PairwiseSignIn
          def self.allowed?(user)
            new(user).refusal.nil?
          end

          def initialize(user)
            @user = user
          end

          # @note Only for the user: the application must not learn it
          def refusal
            return :not_a_person unless user&.human?
            return :unconfirmed_email unless user.primary_email_verified?

            :new_account if allowed_from.future?
          end

          def allowed_from
            user.created_at + minimum_age.days
          end

          def minimum_age
            ::Gitlab::CurrentSettings.oc_pairwise_minimum_account_age
          end

          private

          attr_reader :user
        end
      end
    end
  end
end
