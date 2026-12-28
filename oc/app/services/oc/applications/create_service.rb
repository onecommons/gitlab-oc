# frozen_string_literal: true

module OC
  module Applications # rubocop:disable Gitlab/BoundedContexts -- extends upstream's service
    module CreateService
      extend ::Gitlab::Utils::Override

      override :execute
      def execute
        super
      rescue ::OC::Authn::OauthPairwiseApplication::SectorGoneError
        # rubocop:disable Gitlab/ModuleWithInstanceVariables -- set by upstream's execute
        @application.errors.add(:base, ::OC::Authn::PairwiseIds.source_not_found_message)
        @application
        # rubocop:enable Gitlab/ModuleWithInstanceVariables
      end
    end
  end
end
