# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::Auth::OAuth::AccessPolicy, feature_category: :system_access do
  # A copy of testdata/access_cases.json in tyk-unfurl-auth-middleware, whose
  # Python and Go tests run the same cases.
  describe 'the cases shared with the Tyk plugins' do
    cases = ::Gitlab::Json::SafeParser.parse(File.read(Rails.root.join('oc/spec/fixtures/oauth/access_cases.json')))['cases']
      .select { |shared_case| shared_case.fetch('engines', ['ruby']).include?('ruby') }
      .select { |shared_case| shared_case['user'] && shared_case.fetch('method', 'GET') == 'GET' } # sign-ins only

    it 'has cases to run' do
      expect(cases.size).to be > 50
    end

    cases.each do |shared_case|
      it shared_case['name'] do
        attributes = shared_case['user']
        user = create(:user, admin: attributes.fetch('admin', false), external: attributes.fetch('external', false))
        targets = { 'auth_project' => non_existing_record_id, 'auth_group' => non_existing_record_id }

        if shared_case['project']
          visibility, access = shared_case['project'].values_at('visibility', 'access')
          project = create(:project, visibility.to_sym)
          project.add_member(user, access) if access
          targets['auth_project'] = project.id
        end

        if shared_case['group']
          visibility, access = shared_case['group'].values_at('visibility', 'access')
          group = create(:group, visibility.to_sym)
          group.add_member(user, access) if access
          targets['auth_group'] = group.id
        end

        states = [attributes, *shared_case.values_at('project', 'group')].compact.pluck('state', 'member_state').flatten
        user.block! if states.include?('blocked')
        rules = shared_case['rules'].to_h { |key, value| [key, targets.fetch(key, value)] }

        expect(described_class.new(rules, user).allowed?).to be(shared_case['allowed'])
      end
    end
  end

  describe 'what only GitLab can check' do
    let_it_be(:user) { create(:user) }
    let_it_be(:admin) { create(:admin) }
    let_it_be(:group) { create(:group, :private) }
    let_it_be_with_reload(:project) { create(:project, :private, group: group) }

    def allowed?(rules, for_user = user)
      described_class.new(rules, for_user).allowed?
    end

    it 'checks the other rules for a project everyone can see', :aggregate_failures do
      rules = { 'auth_project' => create(:project, :public).id, 'auth_project_access' => 'public' }
      group_rule = rules.merge('auth_group' => group.id, 'auth_group_access' => 'developer')

      expect(allowed?(rules)).to be(true)
      expect(allowed?(rules.merge('auth_access' => 'normal'))).to be(true)
      expect(allowed?(rules.merge('auth_access' => 'admin'))).to be(false)
      expect(allowed?(group_rule)).to be(false)

      group.add_developer(user)
      expect(allowed?(group_rule)).to be(true)
    end

    it 'counts membership inherited from a group' do
      group.add_developer(user)

      expect(allowed?({ 'auth_project' => project.id, 'auth_project_access' => 'developer' })).to be(true)
    end

    it 'counts a project shared with a group' do
      create(:project_group_link, :developer, project: project, group: create(:group, developers: user))

      expect(allowed?({ 'auth_project' => project.id, 'auth_project_access' => 'developer' })).to be(true)
      expect(allowed?({ 'auth_project' => project.id, 'auth_project_access' => 'maintainer' })).to be(false)
    end

    it 'does not count an access request' do
      create(:project_member, :access_request, :developer, project: project, user: user)

      expect(allowed?({ 'auth_project' => project.id, 'auth_project_access' => 'guest' })).to be(false)
    end

    it 'gives an admin in admin mode nothing they are not a member of', :enable_admin_mode do
      %w[public guest].each do |level|
        expect(allowed?({ 'auth_project' => project.id, 'auth_project_access' => level }, admin)).to be(false)
      end
      expect(allowed?({ 'auth_group' => group.id, 'auth_group_access' => 'guest' }, admin)).to be(false)
    end

    it 'denies a project that is being deleted' do
      project.add_owner(user)
      project.update_column(:pending_delete, true)

      expect(allowed?({ 'auth_project' => project.id })).to be(false)
    end

    it 'denies a missing user only when there are rules' do
      expect(allowed?({ 'auth_access' => 'external' }, nil)).to be(false)
      expect(allowed?({}, nil)).to be(true)
    end
  end
end
