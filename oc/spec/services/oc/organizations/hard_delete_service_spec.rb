# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Organizations::HardDeleteService, feature_category: :organization do
  let_it_be(:user) { create(:user) }
  let_it_be_with_refind(:organization) { create(:organization) }
  let_it_be(:kept) { create(:oauth_application, :oc_pairwise) }

  let_it_be(:pairwise) { create(:oauth_application, :oc_pairwise, owner: nil, organization: organization) }
  let_it_be(:restricted) { create(:oauth_application, owner: nil, organization: organization) }
  let_it_be(:policy) { create(:oc_oauth_application_access_policy, oauth_application: restricted) }

  before_all do
    create(:organization_user, :owner, organization: organization, user: user)
    organization.soft_delete!(transition_user: user)
  end

  subject(:execute) { described_class.new(organization, current_user: user).execute }

  it 'deletes an organization whose applications have access rules or private user IDs', :aggregate_failures do
    expect(execute).to be_success

    expect(Organizations::Organization.exists?(organization.id)).to be(false)
    expect(Authn::OauthApplication.where(id: [pairwise, restricted, kept])).to contain_exactly(kept)
    expect(OC::Authn::OauthPairwiseApplication.pluck(:oauth_application_id)).to contain_exactly(kept.id)
    expect(OC::Authn::OauthApplicationAccessPolicy.count).to eq(0)
  end

  it 'keeps the applications when the organization cannot be deleted', :aggregate_failures do
    allow(organization).to receive(:destroy!).and_raise(ActiveRecord::RecordNotDestroyed)

    expect { execute }.to raise_error(ActiveRecord::RecordNotDestroyed)

    expect(Authn::OauthApplication.where(id: [pairwise, restricted]).count).to eq(2)
    expect(OC::Authn::OauthApplicationAccessPolicy.count).to eq(1)
  end

  context 'when a deleted user had a wallet' do
    let_it_be_with_reload(:enrollment) { create(:oc_credential_enrollment, user: nil, organization: organization) }

    it 'waits, with a message, until the signing service knows', :aggregate_failures do
      result = execute
      expect(result).to be_error
      expect(result.message).to include('still being disconnected')
      expect(organization.reload).to be_soft_deleted
      expect(described_class.new(organization, current_user: user).async_execute.message).to eq(result.message)

      allow_next_instance_of(OC::Gitlab::CredentialIssuer::Client) do |client|
        allow(client).to receive(:end_enrollment).with(enrollment.number).and_return(Date.tomorrow)
      end
      OC::Authn::EndCredentialEnrollmentsWorker.new.perform
      travel_to(2.minutes.from_now) { OC::Authn::EndCredentialEnrollmentsWorker.new.perform }

      expect(described_class.new(organization, current_user: user).execute).to be_success
      expect(Organizations::Organization.exists?(organization.id)).to be(false)
    end

    it 'does not wait for one that has ended' do
      enrollment.update!(state: :ended)

      expect(execute).to be_success
    end
  end
end
