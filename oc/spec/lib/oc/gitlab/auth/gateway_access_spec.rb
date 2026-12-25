# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Gitlab::Auth::GatewayAccess, feature_category: :system_access do
  def authtype(rules, for_user, method: 'GET', **options)
    described_class.new(rules, for_user, method: method, **options).authtype
  end

  # It replaces the checks of the Tyk plugins, so it has to answer their cases.
  describe 'the cases shared with the Tyk plugins' do
    # Where it deliberately answers something else
    differences = { 'admin non-member fails a membership rule' => 'private' }

    cases = ::Gitlab::Json::SafeParser.parse(File.read(Rails.root.join('oc/spec/fixtures/oauth/access_cases.json')))['cases']
      .select { |shared_case| shared_case.fetch('engines', ['go']).include?('go') }
      .select { |shared_case| shared_case.key?('rules') } # the others are about how a plugin builds the rules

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

        user.block! if attributes && attributes['state'] == 'blocked'
        rules = shared_case['rules'].to_h { |key, value| [key, targets.fetch(key, value)] }
        expected = shared_case['allowed'] ? shared_case['authtype'] : nil

        expect(authtype(rules, user, method: shared_case.fetch('method', 'GET')))
          .to eq(differences.fetch(shared_case['name'], expected))
      end
    end
  end

  describe 'admins' do
    let_it_be(:admin) { create(:admin) }
    let_it_be(:project) { create(:project, :private, group: create(:group, :private)) }

    let(:project_rule) { { 'auth_project' => project.id, 'auth_project_access' => 'owner' } }
    let(:group_rule) { { 'auth_group' => project.group.id, 'auth_group_access' => 'owner' } }

    it 'reach every project and group, without admin mode and for writes too' do
      expect(authtype(project_rule, admin, method: 'POST')).to eq('private')
      expect(authtype(group_rule, admin, method: 'POST')).to eq('private')
    end

    it 'do not when the caller turns that off' do
      expect(authtype(project_rule, admin, admins_pass: false)).to be_nil
      expect(authtype(group_rule, admin, admins_pass: false)).to be_nil
    end

    it 'are denied when blocked, or when the target does not exist' do
      expect(authtype({ 'auth_project' => non_existing_record_id }, admin)).to be_nil
      expect(authtype({ 'auth_group' => non_existing_record_id }, admin)).to be_nil

      expect(authtype(project_rule, create(:admin, :blocked))).to be_nil
    end
  end

  describe 'authtype' do
    let_it_be(:user) { create(:user) }

    it 'is public only for what a guest can see' do
      rules = { 'auth_project_access' => 'public' }

      expect(authtype(rules.merge('auth_project' => create(:project, :public).id), user)).to eq('public')
      expect(authtype(rules.merge('auth_project' => create(:project, :internal).id), user)).to eq('private')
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
