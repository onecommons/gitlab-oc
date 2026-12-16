# frozen_string_literal: true

require 'spec_helper'

# Upstream's spec uses fast_spec_helper, where Rails has no application.
RSpec.describe Gitlab::Logger, feature_category: :scalability do
  describe '.rotation' do
    it "keeps one old file at Rails' log_file_size" do
      allow(Rails.application.config).to receive(:log_file_size).and_return(100.megabytes)

      expect(described_class.rotation).to eq([1, 100.megabytes])
    end

    it 'does not rotate without a log_file_size' do
      allow(Rails.application.config).to receive(:log_file_size).and_return(nil)

      expect(described_class.rotation).to eq([])
    end

    it 'rotates the built logger' do
      allow(Rails.application.config).to receive(:log_file_size).and_return(100.megabytes)
      allow(described_class).to receive(:file_name_noext).and_return('log')

      expect(described_class).to receive(:new).with(anything, 1, 100.megabytes, level: anything)

      described_class.build
    end
  end
end
