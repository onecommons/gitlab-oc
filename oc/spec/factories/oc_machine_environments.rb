# frozen_string_literal: true

FactoryBot.define do
  factory :oc_machine_environment, class: 'OC::Environments::MachineEnvironment' do
    project
    sequence(:name) { |n| "production.app-#{n}" }
    version { SecureRandom.uuid }
    content { "DB_PASSWORD='example'\n" }
  end
end
