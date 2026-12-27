# frozen_string_literal: true

module OC
  module OauthAccessToken
    extend ::Gitlab::Utils::Override

    # @note Rendered by /oauth/token/info
    override :as_json
    def as_json(...)
      application&.oc_pairwise? ? super.except(:resource_owner_id) : super
    end
  end
end
