# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'gitlab:oc:give_up_credential_enrollments', :silence_stdout, feature_category: :system_access do
  let(:user) { create(:user) }
  let(:organization) { user.organization }

  before do
    Rake.application.rake_require('tasks/oc/credential_enrollments', [Rails.root.join('oc/lib').to_s])
  end

  it 'deletes only the rows of deleted users in the organization' do
    create(:oc_credential_enrollment, user: nil, organization: organization)
    kept = create(:oc_credential_enrollment, user: user)
    elsewhere = create(:oc_credential_enrollment, user: nil, organization: create(:organization))

    run_rake_task('gitlab:oc:give_up_credential_enrollments', organization.id)

    expect(OC::Authn::CredentialEnrollment.all).to contain_exactly(kept, elsewhere)
  end
end
