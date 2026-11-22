# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'gitlab:oc:backfill_blueprint_deployments rake task', feature_category: :continuous_delivery do
  before do
    Rake.application.rake_require 'tasks/oc/blueprint_deployments', [Rails.root.join('oc/lib').to_s]
  end

  it 'prints what the backfill did' do
    allow_next_instance_of(OC::Environments::BackfillBlueprintDeploymentsService) do |service|
      allow(service).to receive(:execute).and_return(ServiceResponse.success(payload: { scanned: 3, recorded: 2 }))
    end

    expect { run_rake_task('gitlab:oc:backfill_blueprint_deployments') }
      .to output("scanned: 3\nrecorded: 2\n").to_stdout
  end
end
