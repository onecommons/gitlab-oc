# frozen_string_literal: true

FactoryBot.define do
  factory :oc_credential_enrollment, class: 'OC::Authn::CredentialEnrollment' do
    user
    organization { user.organization }
    state { :active }
  end
end
