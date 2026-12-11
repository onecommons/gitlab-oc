# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        module User
          extend ::Gitlab::Utils::Override

          protected

          # Maintenance mode leaves SSO sign-in open, but a first sign-in would
          # create an account (and a dashboard) mid-backup.
          override :signup_enabled?
          def signup_enabled?
            super && !::Gitlab::Database.read_only?
          end
        end
      end
    end
  end
end
