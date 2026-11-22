# frozen_string_literal: true

module OC
  # A blueprint deployment is a `created` event whose target is the
  # OC::Environments::BlueprintDeployment row, recorded in the dashboard
  # project that ran it. It is visible to whoever can read that dashboard.
  module Event
    extend ActiveSupport::Concern
    extend ::Gitlab::Utils::Override

    OC_BLUEPRINT_DEPLOYMENT_TYPE = 'OC::Environments::BlueprintDeployment'

    prepended do
      scope :oc_for_blueprint_deployment, -> { where(target_type: OC_BLUEPRINT_DEPLOYMENT_TYPE) }
    end

    class_methods do
      extend ::Gitlab::Utils::Override

      # Counted so the dashboard reaches User#contributed_projects, which the
      # contributions calendar starts from.
      override :contributions
      def contributions
        super.or(oc_for_blueprint_deployment.for_action(:created))
      end
    end

    def oc_blueprint_deployment?
      target_type == OC_BLUEPRINT_DEPLOYMENT_TYPE
    end

    override :action_name
    def action_name
      oc_blueprint_deployment? ? 'oc_deployed' : super
    end

    protected

    override :capabilities
    def capabilities
      abilities = super
      abilities.merge(read_project: abilities[:read_project] + %i[oc_blueprint_deployment?])
    end
  end
end
