# frozen_string_literal: true

FactoryBot.modify do
  factory :oauth_application do
    trait :oc_pairwise do
      sequence(:redirect_uri) { |n| "https://provider#{n}.example.com/callback" }
      scopes { 'openid' }
      confidential { true }
      oc_pairwise_ids { '1' }
    end
  end
end
