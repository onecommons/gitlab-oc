# frozen_string_literal: true

module OC
  module Gitlab
    # Keeps other sites from loading what only some users can see. An <img> that points
    # at a private picture tells the site around it whether the visitor has access.
    module CrossOriginResource
      HEADER = 'Cross-Origin-Resource-Policy'
      VALUE = 'same-origin'

      # What serves files, and can be limited to members in a public project
      FEATURES = %i[repository issues merge_requests wiki snippets builds package_registry].freeze

      def self.restricted?(resource)
        return false if resource.nil?
        return true unless resource.public?
        return false unless resource.is_a?(::Project)

        !resource.public_builds? || FEATURES.any? do |feature|
          resource.project_feature&.access_level(feature) == ::ProjectFeature::PRIVATE
        end
      end
    end
  end
end
