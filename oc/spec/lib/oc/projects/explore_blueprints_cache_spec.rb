# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Projects::ExploreBlueprintsCache, :use_clean_rails_memory_store_caching,
  feature_category: :groups_and_projects do
  let_it_be(:onecommons) { create(:group, :public, path: 'onecommons') }
  let_it_be(:verified) { create(:group, :public, path: 'blueprints', parent: onecommons) }
  let_it_be(:public_blueprint) { create(:project, :public, namespace: verified) }
  let_it_be(:private_blueprint) { create(:project, :private, namespace: verified) }

  before_all do
    [public_blueprint, private_blueprint].each do |project|
      project.custom_attributes.create!(key: 'unfurl_type', value: OC::UNFURL_BLUEPRINT)
    end
  end

  def cached
    ::Gitlab::Json::SafeParser.parse(described_class.read)
  end

  def nodes
    cached.dig('data', 'projects', 'nodes')
  end

  it 'is empty until the first refresh' do
    expect(described_class.read).to be_nil
  end

  it 'stores the page with the variables it was fetched with' do
    expect(described_class.refresh).to be(true)
    expect(cached['variables']).to eq(described_class::VARIABLES)
  end

  # Every anonymous visitor is shown the same copy.
  it 'holds only what an anonymous visitor may see' do
    described_class.refresh

    expect(nodes.pluck('fullPath')).to contain_exactly(public_blueprint.full_path)
  end

  # Without them Apollo can't store the page, and the tab requests it instead.
  it 'names the type of every object' do
    described_class.refresh
    projects = cached.dig('data', 'projects')

    expect([projects, projects['pageInfo'], nodes.first, nodes.first['namespace']].pluck('__typename'))
      .to eq(%w[ProjectConnection PageInfo Project Namespace])
  end

  it 'keeps the previous page when the query fails' do
    described_class.refresh
    allow(GitlabSchema).to receive(:execute).and_return({ 'errors' => [{ 'message' => 'failed' }] })

    expect(described_class.refresh).to be(false)
    expect(nodes.pluck('fullPath')).to contain_exactly(public_blueprint.full_path)
  end
end
