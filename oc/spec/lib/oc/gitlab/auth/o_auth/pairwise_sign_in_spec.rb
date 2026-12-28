# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::Auth::OAuth::PairwiseSignIn, :freeze_time, feature_category: :system_access do
  subject(:refusal) { described_class.new(user).refusal }

  let(:created_at) { 1.day.ago }
  let(:user) { build(:user, created_at: created_at) }

  it { is_expected.to be_nil }

  context 'when the account is a second too new' do
    let(:created_at) { 1.day.ago + 1.second }

    it { is_expected.to eq(:new_account) }
  end

  context 'when there is no minimum age' do
    let(:created_at) { Time.current }

    before do
      stub_application_setting(oc_pairwise_minimum_account_age: 0)
    end

    it { is_expected.to be_nil }
  end

  context 'when the email address is not confirmed' do
    let(:user) { build(:user, :unconfirmed, created_at: created_at) }

    it { is_expected.to eq(:unconfirmed_email) }
  end

  context 'when a sign-in provider gave no email address' do
    let(:user) { build(:user, email: 'temp-email-for-oauth-1@gitlab.localhost', created_at: created_at) }

    it { is_expected.to eq(:unconfirmed_email) }
  end

  it 'refuses accounts that are not people', :aggregate_failures do
    [build(:user, :project_bot), build(:user, :service_account), nil].each do |account|
      expect(described_class.new(account).refusal).to eq(:not_a_person)
    end
  end

  describe 'the setting', type: :model do
    subject(:setting) { ApplicationSetting.new }

    it 'is 1 day unless an administrator changes it' do
      expect(setting.oc_pairwise_minimum_account_age).to eq(1)
    end

    it { is_expected.to allow_values(0, 1, 365).for(:oc_pairwise_minimum_account_age) }
    it { is_expected.not_to allow_values(-1, 366, 1.5, nil).for(:oc_pairwise_minimum_account_age) }
  end
end
