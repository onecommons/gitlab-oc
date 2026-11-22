# frozen_string_literal: true

module OC
  module EventCreateService
    # Credits the deployer on their profile; see OC::Event for how it is shown.
    def oc_deploy_blueprint(deployment, current_user)
      create_record_event(deployment, current_user, :created)
    end
  end
end
