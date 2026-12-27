# frozen_string_literal: true

module OC
  module Gitlab
    module DoorkeeperSecretStoring
      module Token
        module RoutableAccessToken
          extend ActiveSupport::Concern

          class_methods do
            extend ::Gitlab::Utils::Override

            # @note A routable token holds the user's ID, which its bearer can read
            override :enabled?
            def enabled?(options)
              !options[:application]&.oc_pairwise? && super
            end
          end
        end
      end
    end
  end
end
