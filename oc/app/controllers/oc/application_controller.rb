# frozen_string_literal: true

module OC
  module ApplicationController
    extend ActiveSupport::Concern
    extend ::Gitlab::Utils::Override

    prepended do
      after_action :oc_restrict_cross_origin_use
    end

    private

    # @note Sends the headers, so after_action would be too late
    override :send_file
    def send_file(...)
      oc_restrict_cross_origin_use
      super
    end

    def oc_restrict_cross_origin_use
      return if response.committed?
      return unless ::OC::Gitlab::CrossOriginResource.restricted?(oc_served_resource)

      headers[::OC::Gitlab::CrossOriginResource::HEADER] = ::OC::Gitlab::CrossOriginResource::VALUE
    end

    # @note What decides who can see the response
    def oc_served_resource
      [@project, @group].find { |resource| resource.is_a?(::Project) || resource.is_a?(::Group) }
    end
  end
end
