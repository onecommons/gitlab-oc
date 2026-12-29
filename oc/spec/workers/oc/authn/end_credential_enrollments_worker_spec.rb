# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::EndCredentialEnrollmentsWorker, feature_category: :system_access do
  let_it_be(:user) { create(:user) }
  let_it_be(:organization) { user.organization }

  let(:client) { instance_double(OC::Gitlab::CredentialIssuer::Client) }
  let(:last_day) { Date.new(2027, 2, 28) }

  before do
    allow(OC::Gitlab::CredentialIssuer::Client).to receive(:new).and_return(client)
    allow(client).to receive(:end_enrollment).and_return(last_day)
  end

  def enrollment(**attributes)
    create(:oc_credential_enrollment, organization: organization, **attributes)
  end

  it 'ends the wallet that a user lost, and keeps the row', :aggregate_failures do
    lost = enrollment(user: user, state: :ending, updated_at: 2.minutes.ago)
    number = lost.number
    described_class.new.perform

    expect(client).to have_received(:end_enrollment).with(number).once
    expect(lost.reload).to have_attributes(state: 'ended', delete_after: last_day, number: nil)

    described_class.new.perform
    expect(client).to have_received(:end_enrollment).once
  end

  it 'ends the wallet of a deleted user, and deletes the row', :aggregate_failures do
    deleted = create(:user)
    orphan = enrollment(user: deleted)
    deleted.destroy!
    described_class.new.perform
    expect(client).not_to have_received(:end_enrollment) # a request may still be running

    travel_to(2.minutes.from_now) { described_class.new.perform }
    expect(client).to have_received(:end_enrollment).with(orphan.number)
    expect(OC::Authn::CredentialEnrollment.exists?(orphan.id)).to be(false)
  end

  it 'leaves wallets in use alone, and those that a request may still be using' do
    enrollment(user: user)
    enrollment(user: create(:user), state: :ending)
    described_class.new.perform

    expect(client).not_to have_received(:end_enrollment)
  end

  it 'takes a wallet that the service does not know as ended' do
    allow(client).to receive(:end_enrollment).and_return(nil)
    lost = enrollment(user: user, state: :ending, updated_at: 2.minutes.ago)
    described_class.new.perform

    expect(lost.reload).to have_attributes(state: 'ended', delete_after: nil)
  end

  it 'waits for the credentials of a wallet that the service has forgotten' do
    allow(client).to receive(:end_enrollment).and_return(nil)
    lost = enrollment(user: user, state: :ending, updated_at: 2.minutes.ago, latest_expires: last_day)
    described_class.new.perform

    expect(lost.reload).to have_attributes(state: 'ended', delete_after: last_day)
  end

  it 'tries again when the service does not answer', :aggregate_failures do
    lost = enrollment(user: user, state: :ending, updated_at: 2.minutes.ago)
    allow(client).to receive(:end_enrollment).and_raise(OC::Gitlab::CredentialIssuer::Client::UnavailableError)
    expect { described_class.new.perform }.not_to change { lost.reload.attributes }

    allow(client).to receive(:end_enrollment).and_return(last_day)
    described_class.new.perform
    expect(lost.reload).to be_ended
  end

  it 'goes on after one that the service refuses' do
    first, second = Array.new(2) { enrollment(user: nil, state: :ending, updated_at: 2.minutes.ago) }
    allow(client).to receive(:end_enrollment).with(first.number)
      .and_raise(OC::Gitlab::CredentialIssuer::Client::RefusedError, 'malformed')
    described_class.new.perform

    expect(OC::Authn::CredentialEnrollment.where(id: [first, second])).to contain_exactly(first)
  end

  it 'deletes what no limit needs any more' do
    old = enrollment(user: user, state: :ended, updated_at: 366.days.ago)
    newest = enrollment(user: user, state: :ended, updated_at: 366.days.ago)
    recent = enrollment(user: create(:user), state: :ended, updated_at: 364.days.ago)
    without_user = enrollment(user: nil, state: :ended)
    described_class.new.perform

    expect(OC::Authn::CredentialEnrollment.where(id: [old, newest, recent, without_user]))
      .to contain_exactly(newest, recent)
  end

  it 'has a schedule' do
    schedule = YAML.safe_load_file(Gitlab::SidekiqConfig::CronJobs::OC_SCHEDULE_PATH)

    expect(schedule.values.pluck('class')).to include(described_class.name)
  end
end
