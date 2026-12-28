# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Environments::MachineEnvironment, feature_category: :continuous_delivery do
  let_it_be_with_reload(:record) { create(:oc_machine_environment) }

  let(:credential) { SecureRandom.urlsafe_base64(32) }

  def stored(column)
    described_class.connection.select_value(
      "SELECT #{column} FROM oc_machine_environments WHERE id = #{record.id.to_i}")
  end

  it 'stores neither the content nor the tokens as they are', :aggregate_failures do
    token = record.issue_enrollment_token!
    described_class.enroll(token, credential)

    expect(described_class.find(record.id).content).to eq(record.content)
    expect(stored(:content)).to be_present
    expect(stored(:content)).not_to include('example')
    expect(stored(:enrollment_token_digest)).to be_present
    expect(stored(:enrollment_token_digest)).not_to include(token)
    expect(stored(:credential_digest)).to be_present
    expect(stored(:credential_digest)).not_to include(credential)
  end

  it 'has room for the largest content that is allowed', :aggregate_failures do
    content = SecureRandom.alphanumeric(described_class::MAX_CONTENT_SIZE)

    expect(record.update(content: content)).to be(true)
    expect(record.update(content: "#{content}x")).to be(false)
  end

  describe '.enroll' do
    let!(:token) { record.issue_enrollment_token! }

    it 'lets only the first credential in, however often it asks', :aggregate_failures do
      expect(described_class.enroll(token, credential)).to eq(record)
      expect(described_class.enroll(token, credential)).to eq(record)
      expect(described_class.enroll(token, SecureRandom.urlsafe_base64(32))).to be_nil
      expect(described_class.for_credential(credential)).to eq(record)
    end

    it 'refuses an expired token, also for a machine that enrolled', :aggregate_failures do
      described_class.enroll(token, credential)

      travel_to(described_class::ENROLLMENT_TOKEN_LIFETIME.from_now + 1.second) do
        expect(described_class.enroll(token, credential)).to be_nil
        expect(described_class.for_credential(credential)).to eq(record)
      end
    end

    it 'refuses a token that was replaced, and keeps the old machine until a new one enrolls', :aggregate_failures do
      described_class.enroll(token, credential)
      new_token = record.reload.issue_enrollment_token!
      new_credential = SecureRandom.urlsafe_base64(32)

      expect(described_class.enroll(token, credential)).to be_nil
      expect(described_class.for_credential(credential)).to eq(record)

      expect(described_class.enroll(new_token, new_credential)).to eq(record)
      expect(described_class.for_credential(credential)).to be_nil
      expect(described_class.for_credential(new_credential)).to eq(record)
    end

    it 'refuses a token that is replaced while a machine uses it' do
      found = described_class.find_by_enrollment_token(token)
      allow(described_class).to receive(:find_by_enrollment_token).with(token).and_return(found)
      described_class.find(record.id).issue_enrollment_token!

      expect(described_class.enroll(token, credential)).to be_nil
    end

    it 'refuses credentials that could be guessed', :aggregate_failures do
      [nil, '', 'short', "#{'a' * 42}\n", 'a' * 129].each do |weak|
        expect(described_class.enroll(token, weak)).to be_nil
      end
    end

    it 'refuses machines of a project that is being deleted', :aggregate_failures do
      described_class.enroll(token, credential)
      record.project.update!(pending_delete: true)

      expect(described_class.enroll(token, credential)).to be_nil
      expect(described_class.for_credential(credential)).to be_nil
    end
  end

  it 'is deleted with its project' do
    expect { record.project.delete }.to change { described_class.count }.by(-1)
  end
end
