# frozen_string_literal: true

module OC
  module Oauth
    module AuthorizationsController
      extend ActiveSupport::Concern

      prepended do
        # Before the action, so that neither a trusted application nor a
        # remembered consent skips it.
        before_action :oc_enforce_access_policy, only: [:new, :create] # rubocop:disable Rails/LexicallyScopedActionFilter -- upstream's actions
      end

      private

      def oc_enforce_access_policy
        return unless pre_auth.authorizable?
        return if ::OC::Gitlab::Auth::OAuth::AccessPolicy.allowed?(pre_auth.client.application, current_user)

        redirect_or_render(authorization.deny)
      end
    end
  end
end
