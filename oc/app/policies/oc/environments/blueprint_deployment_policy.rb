# frozen_string_literal: true

module OC
  module Environments
    # A deployment is as visible as the dashboard that ran it.
    class BlueprintDeploymentPolicy < ::BasePolicy
      delegate { @subject.deployed_project }
    end
  end
end
