# frozen_string_literal: true

module OC
  module OauthAccessToken
    extend ::Gitlab::Utils::Override
    include ::Gitlab::Utils::StrongMemoize

    # @note Nothing removes a token created while its application is being deleted
    override :accessible?
    def accessible?
      return false unless super
      return true unless oc_hides_user?

      oc_application_state == :pairwise && ::User.active.id_in(resource_owner_id).exists?
    end

    # @note Rendered by /oauth/token/info
    override :as_json
    def as_json(...)
      oc_hides_user? ? super.except(:resource_owner_id) : super
    end

    # @note Also true once the application is gone, because it may have been a pairwise one
    def oc_hides_user?
      oc_application_state != :ordinary
    end

    # @note Raises rather than let a pairwise application pass for an ordinary one
    def oc_pairwise_application
      return unless oc_hides_user?

      application&.oc_pairwise_application || raise(::OC::Authn::OauthPairwiseApplication::MissingError)
    end

    private

    # @note One query, so that a deletion can't fall between looking for the application
    #   and for its pairwise row. No state ever becomes :ordinary, so it can be kept.
    def oc_application_state
      return :ordinary if application_id.nil?

      id, pairwise_id = ::Authn::OauthApplication.where(id: application_id)
        .left_joins(:oc_pairwise_application)
        .pick(:id, ::OC::Authn::OauthPairwiseApplication.arel_table[:id])
      return :deleted if id.nil?

      pairwise_id ? :pairwise : :ordinary
    end
    strong_memoize_attr :oc_application_state
  end
end
