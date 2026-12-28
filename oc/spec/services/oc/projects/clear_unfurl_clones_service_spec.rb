# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Projects::ClearUnfurlClonesService, feature_category: :source_code_management do
  let_it_be(:group) { create(:group) }
  let_it_be(:project) { create(:project, namespace: group) }
  let_it_be(:other_project) { create(:project, namespace: group) }

  let(:requests) { [] }
  let(:answer) { { status: 200 } }

  before do
    allow(OC::Repositories::UnfurlServer).to receive(:internal_url).and_return('http://unfurl.test')
    stub_request(:post, %r{\Ahttp://unfurl.test/clear_project_file_cache\?}).to_return do |request|
      query = request.uri.query_values
      requests << [query['auth_project'], query['force']]
      answer
    end
  end

  def row(kind, project: nil, path: project&.full_path, **payload)
    build(:oc_cloudmap_event, kind: kind, project: project, organization_id: group.organization_id,
      project_path: path, payload: payload.deep_stringify_keys)
  end

  def clear(*rows)
    described_class.new(rows).execute
  end

  it 'forces it for a deleted project, whatever its visibility was' do
    expect(clear(row(:project_deleted, path: 'group/gone', visibility: 'private'))).to be(true)

    expect(requests).to eq([['group/gone', 'true']])
  end

  it 'also clears the path from before the deletion was scheduled' do
    clear(row(:project_deleted, path: 'group-deletion_scheduled-5/sub/gone-deletion_scheduled-12'))

    expect(requests).to match_array([
      ['group-deletion_scheduled-5/sub/gone-deletion_scheduled-12', 'true'], ['group/sub/gone', 'true']
    ])
  end

  it "does not force it for a path that is another project's now" do
    clear(row(:project_deleted, path: project.full_path))

    expect(requests).to eq([[project.full_path, nil]])
  end

  it 'never forces it for the cloudmap' do
    clear(row(:project_deleted, path: OC::UNFURL_CLOUDMAP_PROJECT))

    expect(requests).to eq([[OC::UNFURL_CLOUDMAP_PROJECT, nil]])
  end

  it 'clears a project once for one change of visibility' do
    clear(row(:visibility_changed, project: project), row(:metadata_changed, project: project,
      changed: %w[visibility_level]))

    expect(requests).to eq([[project.full_path, nil]])
  end

  it 'clears the old path of a renamed project' do
    clear(row(:metadata_changed, project: project, changed: %w[path], old_path: 'group/old'))

    expect(requests).to eq([['group/old', nil]])
  end

  it 'clears every path of projects that moved more than once' do
    clear(
      row(:metadata_changed, project: project, changed: %w[path], old_path: 'first/old-name'),
      row(:namespace_moved, path: 'second', old_path: 'first', project_ids: [project.id, other_project.id]),
      row(:namespace_moved, path: group.full_path, old_path: 'second', project_ids: [project.id, other_project.id])
    )

    expect(requests.map(&:first)).to match_array([
      'first/old-name', "first/#{project.path}", "second/#{project.path}",
      "first/#{other_project.path}", "second/#{other_project.path}"
    ])
    expect(requests.map(&:last)).to all(be_nil)
  end

  it 'leaves projects alone that changed in other ways' do
    clear(row(:metadata_changed, project: project, changed: %w[topics]), row(:pipeline_finished, project: project),
      row(:group_archived, path: group.full_path, project_ids: [project.id]))

    expect(requests).to be_empty
  end

  context 'when the server fails' do
    let(:answer) { { status: 503 } }

    it 'stops, for the caller to try again', :aggregate_failures do
      expect(clear(row(:project_deleted, path: 'a/b'), row(:project_deleted, path: 'c/d'))).to be(false)
      expect(requests.size).to eq(1)
    end
  end

  context 'when the server keeps failing', :clean_gitlab_redis_shared_state do
    let(:rows) { [row(:project_deleted, path: 'next/one'), row(:project_deleted, path: failing)] }
    let(:attempts) { described_class::MAX_ATTEMPTS }
    let(:server) { stub_request(:post, %r{\Ahttp://unfurl.test/clear_project_file_cache\?}) }
    let(:failing) { 'failing/one' }

    def fail_with(failure)
      server.to_return do |request|
        path = request.uri.query_values['auth_project']
        requests << path
        next { status: 200 } unless path == failing

        failure.is_a?(Integer) ? { status: failure } : raise(failure)
      end
    end

    [500, Net::ReadTimeout].each do |failure|
      it "skips the project after a while and does the next one, for #{failure}", :aggregate_failures do
        fail_with(failure)

        (attempts - 1).times { expect(clear(*rows)).to be(false) }
        expect(requests.uniq).to eq([failing])

        expect(Gitlab::AppLogger).to receive(:error).with(hash_including(Labkit::Fields::GL_PROJECT_PATH => failing,
          attempts: attempts))
        expect(clear(*rows)).to be(true)
        expect(requests.last).to eq('next/one')
      end
    end

    it 'starts counting again after it worked', :aggregate_failures do
      fail_with(500)
      (attempts - 1).times { clear(*rows) }

      server.to_return(status: 200)
      expect(clear(*rows)).to be(true)

      fail_with(500)
      expect(clear(*rows)).to be(false)
    end

    [502, 503, 504, 429, Errno::ECONNREFUSED, Net::OpenTimeout].each do |outage|
      it "never skips a project because the server is down, for #{outage}" do
        fail_with(outage)

        expect(Array.new(attempts + 2) { clear(*rows) }).to all(be(false))
      end
    end
  end

  context 'when the server refuses a path' do
    let(:answer) { { status: 400 } }

    it 'goes on, because it would refuse it again', :aggregate_failures do
      expect(Gitlab::AppLogger).to receive(:warn).with(hash_including(status: 400)).twice

      expect(clear(row(:project_deleted, path: 'a/b'), row(:project_deleted, path: 'c/d'))).to be(true)
      expect(requests.size).to eq(2)
    end
  end

  context 'when the server keeps a clone' do
    let(:answer) do
      { status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { kept: [{ path: 'public/a/b', reason: 'uncommitted changes' }] }.to_json }
    end

    it 'logs which and why' do
      expect(Gitlab::AppLogger).to receive(:warn).with(hash_including(
        Labkit::Fields::GL_PROJECT_PATH => project.full_path,
        kept: [{ 'path' => 'public/a/b', 'reason' => 'uncommitted changes' }]))

      clear(row(:visibility_changed, project: project))
    end
  end
end
