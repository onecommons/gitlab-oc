# frozen_string_literal: true

namespace :gitlab do
  namespace :oc do
    desc 'GitLab | OC | Record blueprint deployments that finished before they were recorded'
    task backfill_blueprint_deployments: :environment do
      counts = OC::Environments::BackfillBlueprintDeploymentsService.new.execute.payload
      puts counts.map { |name, count| "#{name}: #{count}" }
    end
  end
end
