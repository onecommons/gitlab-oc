# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::Auth::GatewayAccess, feature_category: :system_access do
  def authtype(rules, for_user, method: 'GET', **options)
    described_class.new(rules, for_user, method: method, **options).authtype
  end

  # It replaces the checks of the Tyk plugins, so it has to answer their cases.
  describe 'the cases shared with the Tyk plugins' do
    cases = ::Gitlab::Json::SafeParser.parse(File.read(Rails.root.join('oc/spec/fixtures/oauth/access_cases.json')))['cases']
      .select { |shared_case| shared_case.fetch('engines', ['go']).include?('go') }
      .select { |shared_case| shared_case.key?('rules') } # the others are about how a plugin builds the rules
      .reject { |shared_case| shared_case['rules']['auth_access'].to_s.include?('public') } # plugins leave this out

    it 'has cases to run' do
      expect(cases.size).to be > 50
    end

    cases.each do |shared_case|
      it shared_case['name'] do
        attributes = shared_case['user']
        if attributes
          user = create(:user, admin: attributes.fetch('admin', false), external: attributes.fetch('external', false))
        end

        targets = { 'auth_project' => non_existing_record_id, 'auth_group' => non_existing_record_id }

        shared_case.slice('project', 'group').each do |type, details|
          visibility, access = details.values_at('visibility', 'access')
          target = create(type.to_sym, visibility.to_sym)
          target.add_member(user, access) if access
          targets["auth_#{type}"] = target.id
        end

        states = [attributes, *shared_case.values_at('project', 'group')].compact.pluck('state', 'member_state').flatten
        user.block! if states.include?('blocked')
        rules = shared_case['rules'].to_h { |key, value| [key, targets.fetch(key, value)] }
        expected = shared_case['allowed'] ? shared_case['authtype'] : nil

        expect(authtype(rules, user, method: shared_case.fetch('method', 'GET')))
          .to eq(expected)
      end
    end
  end

  describe 'admins' do
    let_it_be(:admin) { create(:admin) }
    let_it_be(:project) { create(:project, :private, group: create(:group, :private)) }

    let(:project_rule) { { 'auth_project' => project.id, 'auth_project_access' => 'owner' } }
    let(:group_rule) { { 'auth_group' => project.group.id, 'auth_group_access' => 'owner' } }

    it 'need membership like everyone else' do
      expect(authtype(project_rule, admin)).to be_nil
      expect(authtype(group_rule, admin)).to be_nil
      expect(authtype({ 'auth_project' => project.id, 'auth_project_access' => 'public' }, admin)).to be_nil

      project.add_owner(admin)
      expect(authtype(project_rule, admin, method: 'POST')).to eq('private')
    end

    it 'are ordinary accounts when the caller does not want to know' do
      expect(authtype({ 'auth_access' => 'admin' }, admin)).to eq('private')
      expect(authtype({ 'auth_access' => 'admin' }, admin, admin_account: false)).to be_nil
      expect(authtype({ 'auth_access' => 'normal' }, admin, admin_account: false)).to eq('private')
    end
  end

  describe 'authtype' do
    let_it_be(:user) { create(:user) }

    it 'is public only for what a guest can see' do
      rules = { 'auth_project_access' => 'public' }

      expect(authtype(rules.merge('auth_project' => create(:project, :public).id), user)).to eq('public')
      expect(authtype(rules.merge('auth_project' => create(:project, :internal).id), user)).to eq('private')
    end

    it 'is not public when there are rules besides a public project', :aggregate_failures do
      group = create(:group, :private, developers: user)
      rules = { 'auth_project' => create(:project, :public).id, 'auth_project_access' => 'public' }
      account_rule = rules.merge('auth_access' => 'normal')
      group_rule = rules.merge('auth_group' => group.id, 'auth_group_access' => 'developer')

      expect(authtype(account_rule, user)).to eq('private')
      expect(authtype(account_rule, create(:user, :external))).to be_nil
      expect(authtype(rules.merge('auth_access' => 'admin'), user)).to be_nil
      expect(authtype(group_rule, user)).to eq('private')
      expect(authtype(group_rule, create(:user))).to be_nil

      [account_rule, group_rule, rules.merge('auth_group_access' => 'guest'),
        rules.merge('auth_access' => { 'read' => 'normal' })].each do |guest_rules|
        expect(authtype(guest_rules, nil)).to be_nil
        expect(authtype(guest_rules, nil, method: 'DELETE')).to be_nil
      end
    end

    it 'is not public for a public project that asks for a role' do
      project = create(:project, :public, developers: user)
      rules = { 'auth_project' => project.id, 'auth_project_access' => 'developer' }

      expect(authtype(rules, user)).to eq('private')
      expect(authtype(rules, nil)).to be_nil
    end
  end

  it 'denies a method that an account rule leaves out' do
    rules = { 'auth_access' => { 'read' => 'normal' } }

    expect(authtype(rules, create(:user))).to eq('private')
    expect(authtype(rules, create(:user), method: 'POST')).to be_nil
  end
end
