# frozen_string_literal: true

require 'spec_helper'
require_relative '../../../support/helpers/work_item_sync_paths'

# What a push of sync.yml actually says back to the person who pushed it.
#
# The unit specs stop at the exception: OC::Gitlab::Checks::SyncFileCheck raises a
# ForbiddenError with the right message, and SingleChangeAccess runs it. That
# leaves the two hops between there and the pusher untested, and they are where
# a message gets lost rather than mangled -- the internal API has to answer 401
# rather than 403, because on a 403 the custom message is dropped and replaced
# with the generic "API is not accessible", and post-receive has to carry its
# messages in the response body at all.
#
# Past this point nothing is ours: Gitaly prefixes the message with "GitLab: "
# and git prefixes every line with "remote: ", both in their own code.
RSpec.describe 'pushing the work items sync file', feature_category: :source_code_management do
  include APIInternalBaseHelpers

  let_it_be(:owner) { create(:user, :with_namespace) }
  let_it_be(:developer) { create(:user) }
  let_it_be(:owner_key) { create(:key, user: owner) }
  let_it_be(:developer_key) { create(:key, user: developer) }

  # let, not let_it_be: the repository is Gitaly state and does not roll back
  # with the database, so a shared project would carry one example's branch
  # into the next and every seed after the first would collide.
  let(:project) { create(:project, :repository, namespace: owner.namespace) }

  let(:branch) { OC::WorkItems::SYNC_BRANCH }
  let(:path) { OC::WorkItems::SyncFile::PATH }
  let(:instance_uuid) { '11111111-2222-3333-4444-555555555555' }
  let(:peer_uuid) { '99999999-8888-7777-6666-555555555555' }

  let(:valid) do
    <<~YAML
      ---
      _schema: sync@1
      them:
        uuid: #{peer_uuid}
      us:
        uuid: #{instance_uuid}
        sync:
          them:
            import: all
    YAML
  end

  before do
    stub_const('Gitlab::QueryLimiting::Transaction::THRESHOLD', 200)
    allow(::Gitlab::CurrentSettings).to receive(:uuid).and_return(instance_uuid)
    project.add_developer(developer)
  end

  # Puts the file on the branch and returns the change this push represents,
  # in the form gitlab-shell sends it.
  def commit_sync_file(content, message: 'edit sync.yml')
    oldrev = project.repository.commit(branch)&.sha || Gitlab::Git::SHA1_BLANK_SHA
    action = project.repository.blob_at(branch, path) ? :update : :create

    project.repository.commit_files(
      owner, branch_name: branch, message: message,
      actions: [{ action: action, file_path: path, content: content }])

    "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}"
  end

  # A branch that already exists, so that what follows is an update -- which is
  # what the check looks at.
  def start_branch
    project.repository.create_file(
      owner, "#{peer_uuid}/ids.yml", "---\n", message: 'seed', branch_name: branch)
  end

  describe 'POST /internal/allowed' do
    before do
      start_branch
    end

    it 'refuses the push, and hands back the reason to show the pusher' do
      changes = commit_sync_file(valid.sub('import: all', 'improt: all'))

      push(owner_key, project, changes: changes)

      # 401 rather than 403 on purpose: the API comments that a 403 has the
      # custom message dropped, and the pusher is shown "API is not
      # accessible" instead of anything useful.
      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(json_response['status']).to be(false)

      # Announced the same way a successful push is, because by the time
      # anyone reads it the line already carries git's `remote:` and Gitaly's
      # `GitLab:`, and neither of those says anything about work items.
      expect(json_response['message']).to match(
        %r{\AWork items sync: sync\.yml:\d+: unknown key "improt" in "us/sync/them"})
    end

    # The draft check goes through the same hop, so it reaches the pusher too.
    it 'refuses a push with a malformed issue draft, saying which file and line' do
      oldrev = project.repository.commit(branch).sha
      project.repository.create_file(
        owner, "#{instance_uuid}/_incoming/fix-login.yml", "_schema: issue_draft@1\ntitel: T\n",
        message: 'draft', branch_name: branch)
      changes = "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}"

      push(owner_key, project, changes: changes)

      expect(response).to have_gitlab_http_status(:unauthorized)
      expect(json_response['message']).to match(
        %r{\AWork items sync: #{instance_uuid}/_incoming/fix-login\.yml:2: unknown key "titel"})
    end

    describe 'offline edits to issue files' do
      let(:issue) { create(:issue, project: project, title: 'Old') }
      let(:issue_path) { WorkItemSyncPaths.item_file(project.repository, instance_uuid, issue.iid) }

      before do
        project.enable_work_items_sync!(true)
      end

      def sync_issue
        OC::WorkItems::SyncService.new(project).execute([issue.reload])
        project.repository.commit(branch).sha
      end

      it 'refuses an edit it cannot apply, saying which file' do
        oldrev = sync_issue
        content = YAML.safe_load(project.repository.blob_at(branch, issue_path).data, permitted_classes: [Time])
        project.repository.commit_files(owner, branch_name: branch, message: 'edit', actions: [
          { action: :update, file_path: issue_path, content: content.merge('author_id' => 0).to_yaml }
        ])

        push(owner_key, project, changes: "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}")

        expect(response).to have_gitlab_http_status(:unauthorized)
        expect(json_response['message'])
          .to eq("Work items sync: #{issue_path}: \"author_id\" cannot be changed offline")
      end

      # Every sync commit rewrites issue files from a database that has moved
      # on since the commit before it; refusing one would stop syncing.
      it "allows the installation's own sync commit" do
        oldrev = sync_issue
        issue.update!(title: 'Changed on the web')
        newrev = sync_issue

        push(owner_key, project, changes: "#{oldrev} #{newrev} refs/heads/#{branch}")

        expect(response).to have_gitlab_http_status(:ok)
      end
    end

    it 'allows a push that leaves the file valid' do
      changes = commit_sync_file(valid.sub('import: all', 'import: transferred'))

      push(owner_key, project, changes: changes)

      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response['status']).to be(true)
    end

    it 'allows a push that does not touch the file at all' do
      project.repository.create_file(
        owner, "#{peer_uuid}/issues/1.yml", "---\n", message: 'unrelated', branch_name: branch)

      push(owner_key, project)

      expect(response).to have_gitlab_http_status(:ok)
    end
  end

  describe 'POST /internal/post_receive' do
    let(:changes) { commit_sync_file(valid) }

    # key_id is how gitlab-shell names the pusher, and it is what decides
    # whether this push can authorize an import. Leaving it out makes the
    # pusher nobody, which is a different case entirely.
    def post_receive(as: owner_key, pushing: changes)
      post api('/internal/post_receive'),
        params: {
          gl_repository: gl_repository_for(project), changes: pushing, key_id: as.id
        },
        headers: gitlab_shell_internal_api_request_header
    end

    # Ours, out of whatever else the push has to say -- a first push of a
    # branch also offers to open a merge request for it.
    def sync_message
      json_response['messages'].find do |entry|
        entry['message'].start_with?(OC::PostReceiveService::PREFIX)
      end
    end

    before do
      start_branch
    end

    it 'says what the file it just accepted is going to do' do
      post_receive

      expect(response).to have_gitlab_http_status(:ok)
      expect(sync_message).to match(
        'message' => a_string_including("This instance is 'us'").and(
          a_string_including('imports all from them')),
        'type' => 'basic')
    end

    # The mistake that survives parsing and is invisible without this: a file
    # that is entirely valid and simply describes somebody else.
    context 'when the file names no instance with our uuid' do
      let(:changes) { commit_sync_file(valid.sub(instance_uuid, 'somebody-else')) }

      it 'warns that nothing here will be imported' do
        post_receive

        expect(sync_message).to match(
          'message' => a_string_including('names no instance with this one').and(
            a_string_including(instance_uuid)),
          'type' => 'alert')
      end
    end

    it 'does not offer to open a merge request from the sync branch' do
      post_receive

      expect(json_response['messages'].pluck('message').join("\n")).not_to include('merge request')
    end

    # The other silent one: the file is right, and the push cannot act on it.
    it 'warns a pusher who cannot authorize an import' do
      post_receive(as: developer_key)

      expect(sync_message).to match(
        'message' => a_string_including('Only a push by an Owner'), 'type' => 'alert')
    end

    # The push-time check leaves branch creation alone so that a purge replay
    # can never be refused, which is the one way a broken file lands. Saying so
    # here is the only feedback anybody gets for it.
    context 'when a broken file arrives by creating the branch' do
      let(:changes) do
        project.repository.delete_refs("refs/heads/#{branch}")
        project.repository.expire_branches_cache

        commit_sync_file("---\n_schema: sync@1\nus:\n  sync: {}\n", message: 'replay')
      end

      it 'says why nothing will be imported' do
        post_receive

        expect(sync_message).to match(
          'message' => a_string_including('has no "uuid"').and(
            a_string_including('Nothing will be imported')),
          'type' => 'alert')
      end
    end

    # Every push of this branch runs through here, and most of them are the
    # sync writing its own files. Only an edit to the control file is worth a
    # word.
    it 'says nothing when the push leaves the file alone' do
      commit_sync_file(valid)
      before_sha = project.repository.commit(branch).sha
      after_sha = project.repository.create_file(
        owner, "#{peer_uuid}/issues/2.yml", "---\n", message: 'unrelated', branch_name: branch)

      post_receive(pushing: "#{before_sha} #{after_sha} refs/heads/#{branch}")

      expect(sync_message).to be_nil
    end

    it 'says nothing about a push to any other branch' do
      post_receive(pushing: "#{Gitlab::Git::SHA1_BLANK_SHA} #{project.commit.sha} refs/heads/master")

      expect(sync_message).to be_nil
    end

    describe 'issue drafts' do
      def push_drafts(files)
        oldrev = project.repository.commit(branch).sha
        actions = files.map do |name, content|
          { action: :create, file_path: "#{instance_uuid}/_incoming/#{name}", content: content }
        end
        project.repository.commit_files(owner, branch_name: branch, message: 'drafts', actions: actions)

        "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}"
      end

      def draft(extra = {})
        { '_schema' => 'issue_draft@1', 'title' => 'T' }.merge(extra).to_yaml
      end

      def draft_lines
        json_response['messages'].map { |entry| entry['message'] }.select { |text| text.include?('draft') }
      end

      before do
        allow_next_found_instance_of(Project) do |found|
          allow(found).to receive(:work_items_sync_enabled?).and_return(true)
        end
      end

      it 'says which drafts will be created, which were already, and which this pusher cannot create' do
        create(:oc_work_item_draft, project: project, key: 'old-one')

        post_receive(as: developer_key, pushing: push_drafts(
          'fix-login.yml' => draft,
          'old-one.yml' => draft,
          'nobody.yml' => draft('assignees' => ['nobody-here'])
        ))

        refusal = json_response['messages'].find { |entry| entry['message'].include?('cannot be created by you') }
        expect(refusal['type']).to eq('alert')
        expect(draft_lines.join("\n")).to include(
          'Work items sync: 1 draft will be created (fix-login)',
          'Work items sync: 1 draft already created and will be removed (old-one)',
          'Work items sync: draft nobody cannot be created by you: no user nobody-here can be assigned here')
      end

      context 'in the root _incoming' do
        def push_root(files)
          oldrev = project.repository.commit(branch).sha
          actions = files.map { |path, content| { action: :create, file_path: path, content: content } }
          project.repository.commit_files(owner, branch_name: branch, message: 'drafts', actions: actions)

          "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}"
        end

        it 'counts them as ours while ours is the first installation directory' do
          post_receive(pushing: push_root(
            "#{instance_uuid}/_incoming/a.yml" => draft, '_incoming/b.yml' => draft))

          expect(draft_lines).to include('Work items sync: 2 drafts will be created (a, b)')
        end

        it 'leaves them to the first installation directory when that is a peer\'s' do
          post_receive(pushing: push_root('_incoming/b.yml' => draft))

          expect(draft_lines).to be_empty
        end
      end

      it 'says drafts wait while work items sync is off' do
        allow_next_found_instance_of(Project) do |found|
          allow(found).to receive(:work_items_sync_enabled?).and_return(false)
        end

        post_receive(pushing: push_drafts('a.yml' => draft))

        expect(draft_lines).to include(
          'Work items sync: drafts are not created while work items sync is off for this project')
      end

      it 'says nothing when no draft of ours changed' do
        post_receive(pushing: push_drafts('README.md' => 'notes'))

        expect(draft_lines).to be_empty
      end
    end

    describe 'offline edits' do
      let(:issue) { create(:issue, project: project) }
      let(:issue_path) { WorkItemSyncPaths.item_file(project.repository, instance_uuid, issue.iid) }

      before do
        project.enable_work_items_sync!(true)
      end

      it 'says which issues the push edited' do
        OC::WorkItems::SyncService.new(project).execute([issue])
        oldrev = project.repository.commit(branch).sha
        content = YAML.safe_load(project.repository.blob_at(branch, issue_path).data, permitted_classes: [Time])
        project.repository.commit_files(owner, branch_name: branch, message: 'edit', actions: [
          { action: :update, file_path: issue_path, content: content.merge('title' => 'New').to_yaml }
        ])

        post_receive(pushing: "#{oldrev} #{project.repository.commit(branch).sha} refs/heads/#{branch}")

        expect(json_response['messages'].pluck('message'))
          .to include("Work items sync: edits to 1 issue will be applied (##{issue.iid})")
      end
    end
  end
end
