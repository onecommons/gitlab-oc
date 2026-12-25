# frozen_string_literal: true

FactoryBot.define do
  factory :oc_oauth_application_access_policy, class: 'OC::Authn::OauthApplicationAccessPolicy' do
    oauth_application
    rules { {} }
  end
end
