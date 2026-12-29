# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::CredentialEnrollment, feature_category: :system_access do
  let_it_be(:user) { create(:user) }

  def ended(created_at:, delete_after:, replacement: false)
    create(:oc_credential_enrollment, user: user, state: :ended, created_at: created_at, delete_after: delete_after,
      replacement: replacement)
  end

  describe '.for' do
    it 'starts one, and then returns it' do
      first = described_class.for(user)

      expect(described_class.for(user)).to eq(first)
    end

    it 'returns the one that another request has just started' do
      existing = nil
      allow(described_class).to receive(:start) do
        existing = create(:oc_credential_enrollment, user: user)
        raise ActiveRecord::RecordNotUnique
      end

      expect(described_class.for(user)).to eq(existing)
    end

    it 'allows only one that is active' do
      create(:oc_credential_enrollment, user: user)

      expect { create(:oc_credential_enrollment, user: user) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'locks the user, so that two requests start one after the other' do
      expect(ActiveRecord::QueryRecorder.new { described_class.for(user) }.log)
        .to include(a_string_including('FROM "users"', 'FOR NO KEY UPDATE'))
    end

    it 'waits until the last credential of the old wallet has ended', :aggregate_failures do
      travel_to(Time.utc(2027, 1, 31, 23, 59)) do
        ended(created_at: 1.month.ago, delete_after: Date.new(2027, 1, 31))
        expect(described_class.for(user)).to be_nil
      end

      travel_to(Time.utc(2027, 2, 1)) do
        expect(described_class.for(user)).to have_attributes(replacement: true, state: 'active')
      end
    end

    it 'starts at once if the service did not know the old one' do
      ended(created_at: 1.day.ago, delete_after: nil)

      expect(described_class.for(user)).to be_present
    end

    it 'waits when the yearly replacements are used up', :aggregate_failures do
      start = Time.utc(2027, 1, 1)
      ended(created_at: start - 2.years, delete_after: nil)
      ended(created_at: start, delete_after: nil, replacement: true)
      ended(created_at: start + 10.days, delete_after: nil, replacement: true)

      travel_to(start + 364.days) { expect(described_class.for(user)).to be_nil }
      travel_to(start + 365.days) { expect(described_class.for(user)).to be_present }
    end

    it 'allows no replacement when the setting is 0' do
      stub_application_setting(oc_credentials_yearly_replacements: 0)
      ended(created_at: 2.years.ago, delete_after: nil)

      expect(described_class.for(user)).to be_nil
    end
  end

  describe '#record_credential!' do
    let(:enrollment) { create(:oc_credential_enrollment, user: user) }

    it 'says which credential was the first, and never moves the last day back', :aggregate_failures do
      expect(enrollment.record_credential!(Date.new(2027, 2, 28))).to be(true)
      expect(enrollment.record_credential!(Date.new(2027, 1, 31))).to be(false)
      expect(enrollment.reload.latest_expires).to eq(Date.new(2027, 2, 28))

      enrollment.record_credential!(Date.new(2027, 3, 31))
      expect(enrollment.reload.latest_expires).to eq(Date.new(2027, 3, 31))
    end
  end

  it 'outlives its user' do
    other = create(:user)
    enrollment = create(:oc_credential_enrollment, user: other)
    other.destroy!

    expect(enrollment.reload).to have_attributes(user_id: nil, number: be_present)
  end

  it 'does not show its number when inspected' do
    enrollment = create(:oc_credential_enrollment, user: user)

    expect(enrollment.inspect).not_to include(enrollment.number)
  end
end
