# frozen_string_literal: true

module OC
  module UploadsController
    extend ::Gitlab::Utils::Override

    private

    override :oc_served_resource
    def oc_served_resource
      case model
      when ::Project, ::Group then model
      when ::Note, ::ProjectSnippet then model.project
      when ::AlertManagement::MetricImage then model.alert.project
      end
    end
  end
end
