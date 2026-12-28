# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::OauthApplicationAccessPolicy, feature_category: :system_access do
  let_it_be(:owner) { create(:user, :with_namespace) }
  let_it_be(:group) { create(:group, owners: owner) }
  let_it_be(:subgroup) { create(:group, parent: group) }
  let_it_be_with_refind(:project) { create(:project, group: subgroup) }
  let_it_be(:personal_project) { create(:project, namespace: owner.namespace) }
  let_it_be(:other_group) { create(:group, owners: owner) }
  let_it_be(:other_project) { create(:project, group: other_group) }

  let_it_be_with_reload(:group_application) { create(:oauth_application, :group_owned, owner: group) }
  let_it_be_with_reload(:user_application) { create(:oauth_application, owner: owner) }
  let_it_be_with_reload(:instance_application) { create(:oauth_application, :without_owner) }

  let(:not_found) { /not found, or this application may not use it/ }

  def save(application, settings)
    application.assign_attributes(oc_access_policy_attributes: settings)
    application.save # rubocop:disable Rails/SaveBang -- examples check the result
  end

  describe 'saving' do
    it 'stores the ids of paths' do
      expect(save(group_application, 'auth_project' => project.full_path, 'auth_project_access' => 'developer',
        'auth_group' => group.full_path, 'auth_group_access' => 'reporter', 'access_token_ttl' => '600')).to be(true)

      policy = group_application.reload.oc_access_policy
      expect(policy.rules).to eq('auth_project' => project.id, 'auth_project_access' => 'developer',
        'auth_group' => group.id, 'auth_group_access' => 'reporter')
      expect(policy).to have_attributes(access_token_ttl: 600, organization_id: group_application.organization_id)
      expect(policy.auth_project).to eq(project.full_path)
    end

    it 'shows a minimal level as guest, which the form has an option for' do
      save(group_application, 'auth_project' => project.full_path, 'auth_project_access' => 'minimal')

      expect(group_application.reload.oc_access_policy.auth_project_access).to eq('guest')
    end

    it 'accepts an id' do
      expect(save(group_application, 'auth_project' => project.id.to_s)).to be(true)
      expect(group_application.reload.oc_access_policy.rules).to eq('auth_project' => project.id)
    end

    it 'saves the policy of a new application' do
      application = build(:oauth_application, :group_owned, owner: group,
        oc_access_policy_attributes: { 'auth_group' => group.full_path })

      expect(application.save).to be(true)
      expect(application.reload.oc_access_policy.rules).to eq('auth_group' => group.id)
    end

    it 'creates nothing for a form left empty' do
      expect { save(user_application, 'auth_project' => '', 'auth_project_access' => 'developer', 'auth_access' => '') }
        .not_to change { described_class.count }
    end

    it 'clears the rules when the form is emptied, and keeps them when it is not posted' do
      save(group_application, 'auth_project' => project.full_path)

      group_application.reload.update!(name: 'Renamed')
      expect(group_application.reload.oc_access_policy.rules).to be_present

      save(group_application, 'auth_project' => '', 'auth_project_access' => 'developer')
      expect(group_application.reload.oc_access_policy.rules).to eq({})
    end

    it 'rejects an unknown level and an unknown key' do
      expect(save(group_application, 'auth_project' => project.full_path, 'auth_project_access' => 'king')).to be(false)

      policy = build(:oc_oauth_application_access_policy, oauth_application: instance_application,
        rules: { 'auth_acess' => 'admin' })
      expect(policy).not_to be_valid
    end

    it 'rejects a lifetime outside the bounds of the instance setting' do
      expect(save(user_application, 'access_token_ttl' => '60')).to be(false)
      expect(save(user_application, 'access_token_ttl' => '86400')).to be(false)
    end
  end

  describe 'what rules may reference' do
    it 'limits a group application to its hierarchy, even where the owner has access elsewhere' do
      expect(save(group_application, 'auth_project' => other_project.full_path)).to be(false)
      expect(group_application.errors.full_messages).to include(not_found)
      expect(save(group_application, 'auth_group' => other_group.full_path)).to be(false)
    end

    it 'limits a user application to projects in their personal namespace' do
      expect(save(user_application, 'auth_project' => project.full_path)).to be(false)
      expect(save(user_application, 'auth_group' => group.full_path)).to be(false)
      expect(save(user_application, 'auth_project' => personal_project.full_path)).to be(true)
    end

    it 'lets an instance application reference anything' do
      expect(save(instance_application, 'auth_project' => other_project.full_path, 'auth_group' => group.full_path))
        .to be(true)
      expect(save(instance_application, 'auth_access' => 'admin')).to be(true)
    end

    it 'does not tell a missing project from one it may not use' do
      save(user_application, 'auth_project' => project.full_path)
      existing = user_application.errors.full_messages
      save(user_application, 'auth_project' => 'no/such-project')

      expect(user_application.errors.full_messages).to eq(existing)
    end

    it 'requires a project or group unless the application is the instance\'s' do
      expect(save(user_application, 'auth_access' => 'admin')).to be(false)
      expect(user_application.errors.full_messages).to include('Access rules must name a project or a group.')
    end
  end

  describe '#allows?' do
    before do
      save(group_application, 'auth_project' => project.full_path, 'auth_project_access' => 'developer')
    end

    let(:policy) { described_class.find_by!(oauth_application: group_application) }

    it 'denies everyone once the project has left the group, without blocking other changes' do
      expect(policy.allows?(owner)).to be(true)

      project.update!(namespace: other_group)

      expect(described_class.find(policy.id).allows?(owner)).to be(false)
      expect(Authn::OauthApplication.find(group_application.id).update(name: 'Renamed')).to be(true)
    end

    it 'follows a renamed project, not its path' do
      old_path = project.full_path
      project.update!(path: 'renamed', name: 'Renamed')
      create(:project, group: subgroup, path: old_path.split('/').last)

      expect(policy.auth_project).to eq(project.full_path)
    end
  end

  it 'is not routed to the IAM service while it has rules' do
    stub_feature_flags(proxy_oauth_requests_to_iam_service: true)
    expect(group_application.iam_routing_enabled?).to be(true)

    save(group_application, 'auth_project' => project.full_path)
    expect(group_application.iam_routing_enabled?).to be(false)
  end

  describe 'when the application moves to another organization' do
    let_it_be(:old_organization) { create(:organization) }
    let_it_be(:new_organization) { create(:organization) }
    let_it_be(:member) { create(:user, organization: old_organization) }
    let_it_be(:moved_group) { create(:group, organization: old_organization, owners: member) }

    before_all do
      ::Organizations::OrganizationUser.create_owner(new_organization, member)
    end

    def create_policy(**attributes)
      application = create(:oauth_application, organization: old_organization, **attributes)
      create(:oc_oauth_application_access_policy, oauth_application: application)
    end

    it 'follows with the group that owns it' do
      policy = create_policy(owner_id: moved_group.id, owner_type: 'Namespace')
      other_policy = create_policy(owner: member)

      result = Organizations::Transfer::GroupsService.new(
        group: Group.find(moved_group.id), new_organization: new_organization, current_user: member).execute
      expect(result).to be_success

      expect(policy.reload.organization_id).to eq(new_organization.id)
      expect(other_policy.reload.organization_id).to eq(old_organization.id)
    end

    it 'follows with the user who owns it' do
      policy = create_policy(owner: member)

      Organizations::Transfer::UsersService.new(
        users: User.id_in(member.id), new_organization: new_organization).execute

      expect(policy.reload.organization_id).to eq(new_organization.id)
    end

    it 'cannot lose its policy with the old organization' do
      policy = create_policy(owner: member)
      policy.oauth_application.update_columns(organization_id: new_organization.id)

      expect { old_organization.delete }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end
end
