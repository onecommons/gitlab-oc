# frozen_string_literal: true

module OC
  module Gitlab
    module Auth
      module OAuth
        # The one OAuth application that all wallets for anonymous credentials sign in with
        module Wallet
          SCOPE = 'cloud.unfurl.credential'

          class << self
            # @note Also true while credentials are turned off. The application is then refused,
            #   instead of being treated as an ordinary one.
            def application?(application)
              uid = settings.oc_credentials_application_uid

              uid.present? && application&.uid == uid
            end

            # @note Checked at each request, because the application can be edited after it was chosen
            def usable?(application)
              settings.oc_credentials_enabled && application?(application) && suitable?(application)
            end

            def enabled?
              settings.oc_credentials_enabled && usable?(application)
            end

            def application
              uid = settings.oc_credentials_application_uid

              ::Authn::OauthApplication.by_uid(uid) if uid.present?
            end

            # @note Only an administrator can create or edit an application without an owner
            def suitable?(application)
              application.owner_id.nil? && !application.dynamic? && !application.cimd? &&
                !application.confidential? && !application.trusted? && !application.device_code_enabled? &&
                application.scopes.to_s == SCOPE
            end

            private

            def settings
              ::Gitlab::CurrentSettings
            end
          end
        end
      end
    end
  end
end
