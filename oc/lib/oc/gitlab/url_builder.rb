# frozen_string_literal: true

module OC
  module Gitlab
    module UrlBuilder
      extend ActiveSupport::Concern

      class_methods do
        extend ::Gitlab::Utils::Override

        # A deployment has no page of its own. Its dashboard stands in: it is
        # exactly as visible as the deployment, which the blueprint may not be.
        override :build
        def build(object, **options)
          return super unless object.itself.is_a?(::OC::Environments::BlueprintDeployment)

          instance.project_url(object.deployed_project, **options)
        end
      end
    end
  end
end
