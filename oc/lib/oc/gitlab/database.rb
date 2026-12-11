# frozen_string_literal: true

module OC
  module Gitlab
    module Database
      extend ActiveSupport::Concern

      class_methods do
        extend ::Gitlab::Utils::Override

        # Turns on CE's read-only handling. Only EE exposes maintenance_mode in
        # the UI and API, so set it with gitlab-rails runner.
        override :read_only?
        def read_only?
          !!::Gitlab::CurrentSettings.current_application_settings.try(:maintenance_mode)
        end
      end
    end
  end
end
