# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Projects::RefreshExploreBlueprintsCacheWorker, feature_category: :groups_and_projects do
  it_behaves_like 'an idempotent worker'

  it 'refreshes the cached page' do
    expect(OC::Projects::ExploreBlueprintsCache).to receive(:refresh).and_return(true)

    described_class.new.perform
  end
end
