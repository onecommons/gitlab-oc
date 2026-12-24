# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Projects::ExploreBlueprintsCache, :use_clean_rails_memory_store_caching,
  feature_category: :groups_and_projects do
  let_it_be(:onecommons) { create(:group, :public, path: 'onecommons') }
  let_it_be(:verified) { create(:group, :public, path: 'blueprints', parent: onecommons) }
  let_it_be(:public_blueprint) { create(:project, :public, namespace: verified) }
  let_it_be(:community_blueprint) { create(:project, :public, star_count: 5) }
  let_it_be(:private_blueprint) { create(:project, :private, namespace: verified) }

  before_all do
    [public_blueprint, community_blueprint, private_blueprint].each do |project|
      project.custom_attributes.create!(key: 'unfurl_type', value: OC::UNFURL_BLUEPRINT)
    end
  end

  def cached
    ::Gitlab::Json::SafeParser.parse(described_class.read)
  end

  def page(tab)
    cached.find { |page| page['variables'] == described_class::VARIABLES[tab] }
  end

  def paths(tab)
    page(tab).dig('data', 'projects', 'nodes').pluck('fullPath')
  end

  it 'is empty until the first refresh' do
    expect(described_class.read).to be_nil
  end

  it 'stores a page per tab with the variables it was fetched with' do
    expect(described_class.refresh).to be(true)
    expect(cached.pluck('variables')).to eq(described_class::VARIABLES.values)
  end

  # Every anonymous visitor is shown the same copy.
  it 'holds only what an anonymous visitor may see' do
    described_class.refresh

    expect(paths('verified')).to contain_exactly(public_blueprint.full_path)
    expect(paths('starred')).to eq([community_blueprint, public_blueprint].map(&:full_path))
    expect(paths('all')).to contain_exactly(public_blueprint.full_path, community_blueprint.full_path)
  end

  # Without them Apollo can't store the page, and the tab requests it instead.
  it 'names the type of every object' do
    described_class.refresh
    projects = page('verified').dig('data', 'projects')
    node = projects['nodes'].first

    expect([projects, projects['pageInfo'], node, node['namespace']].pluck('__typename'))
      .to eq(%w[ProjectConnection PageInfo Project Namespace])
  end

  it 'keeps the previous pages when a query fails' do
    described_class.refresh
    previous = described_class.read
    allow(GitlabSchema).to receive(:execute).and_call_original
    allow(GitlabSchema).to receive(:execute)
      .with(anything, hash_including(variables: described_class::VARIABLES['all']))
      .and_return({ 'errors' => [{ 'message' => 'failed' }] })

    expect(described_class.refresh).to be(false)
    expect(described_class.read).to eq(previous)
  end
end
