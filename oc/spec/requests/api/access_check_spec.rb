# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Access checks for the API gateway', feature_category: :system_access do
  let_it_be(:group) { create(:group, :private) }
  let_it_be(:project) { create(:project, :private, group: group) }
  let_it_be(:public_project) { create(:project, :public) }
  let_it_be(:user) { create(:user) }
  let_it_be(:developer) { create(:user, developer_of: project) }
  let_it_be(:admin) { create(:admin) }

  let_it_be(:bot) { create(:user, :project_bot, bot_namespace: group, reporter_of: group) }
  let_it_be(:gateway_token) { create(:personal_access_token, user: bot, scopes: %w[oc_access_check]) }

  let(:developer_rule) { { auth_project: project.full_path, auth_project_access: 'developer' } }

  def check(rules, token: nil, about: nil, method: 'GET', headers: {})
    headers = headers.merge('Private-Token' => token.token) if token
    headers = headers.merge('X-Unfurl-Check-User' => about.to_s) if about

    get api('/oc/access_check'), params: rules.merge(method: method), headers: headers
  end

  def read_user_token(for_user)
    create(:personal_access_token, user: for_user, scopes: %w[read_user])
  end

  describe "with the caller's own credential" do
    it 'answers for the caller' do
      check(developer_rule, token: read_user_token(developer))

      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response).to eq(
        'allowed' => true, 'authtype' => 'private',
        'user' => {
          'id' => developer.id, 'username' => developer.username, 'name' => developer.name,
          'public_email' => developer.public_email, 'email' => developer.email
        }
      )
      expect(response.headers['Cache-Control']).to eq('private, no-store')
    end

    it 'says no more than that a user is denied' do
      check(developer_rule, token: read_user_token(user))

      expect(response).to have_gitlab_http_status(:ok)
      expect(json_response).to eq('allowed' => false)
      expect(response.headers['Cache-Control']).to eq('private, no-store')
    end

    it 'accepts a session cookie' do
      sign_in(developer)
      check(developer_rule)

      expect(json_response).to include('allowed' => true, 'user' => include('id' => developer.id))
    end

    it 'accepts an OAuth token' do
      token = create(:oauth_access_token, resource_owner: developer, scopes: 'read_user')
      check(developer_rule, headers: { 'Authorization' => "Bearer #{token.plaintext_token}" })

      expect(json_response).to include('allowed' => true, 'user' => include('id' => developer.id))
    end

    it 'does not let an admin past the rules of an API', :aggregate_failures do
      oauth_token = create(:oauth_access_token, resource_owner: admin, scopes: 'api')

      [developer_rule, { auth_group: group.full_path, auth_group_access: 'guest' }].each do |rules|
        check(rules, token: read_user_token(admin), method: 'POST')
        expect(json_response).to eq('allowed' => false)

        check(rules, headers: { 'Authorization' => "Bearer #{oauth_token.plaintext_token}" })
        expect(json_response).to eq('allowed' => false)
      end
    end

    it 'does not let an admin past the rules in admin mode', :enable_admin_mode do
      sign_in(admin)
      check(developer_rule)

      expect(json_response).to eq('allowed' => false)
    end

    it "meets the admin account rule with an application's token only if it can read projects", :aggregate_failures do
      { 'read_user' => false, 'read_api' => true, 'api' => true }.each do |scopes, allowed|
        token = create(:oauth_access_token, resource_owner: admin, scopes: scopes)
        check({ auth_access: 'admin' }, headers: { 'Authorization' => "Bearer #{token.plaintext_token}" })

        expect(json_response['allowed']).to be(allowed)
      end

      check({ auth_access: 'admin' }, token: read_user_token(admin))
      expect(json_response['allowed']).to be(true)
    end

    it 'uses the level for the method' do
      rules = { auth_project: project.id, auth_project_access: { read: 'developer', write: 'maintainer' } }

      check(rules, token: read_user_token(developer))
      expect(json_response['allowed']).to be(true)

      check(rules, token: read_user_token(developer), method: 'DELETE')
      expect(json_response['allowed']).to be(false)
    end

    it 'answers the same for a private project and a missing one' do
      [project.full_path, 'no/such-project', non_existing_record_id].each do |target|
        check({ auth_project: target }, token: read_user_token(user))

        expect(response).to have_gitlab_http_status(:ok)
        expect(json_response).to eq('allowed' => false)
      end
    end

    it 'refuses bad tokens instead of answering for a guest' do
      rules = { auth_project: public_project.full_path, auth_project_access: 'public' }
      expired = create(:personal_access_token, :expired, user: developer, scopes: %w[read_user])
      revoked = create(:personal_access_token, :revoked, user: developer, scopes: %w[read_user])

      [expired, revoked].each do |token|
        check(rules, token: token)
        expect(response).to have_gitlab_http_status(:unauthorized)
      end

      check(rules, headers: { 'Private-Token' => 'unknown' })
      expect(response).to have_gitlab_http_status(:unauthorized)

      check(rules, token: create(:personal_access_token, user: developer, scopes: %w[read_repository]))
      expect(response).to have_gitlab_http_status(:forbidden)

      check(rules, token: read_user_token(create(:user, :blocked)))
      expect(response).to have_gitlab_http_status(:forbidden)
    end

    it 'refuses a granular token, whose owner can access more than it can' do
      check(developer_rule, token: create(:granular_pat, user: developer))

      expect(response).to have_gitlab_http_status(:forbidden)
    end
  end

  describe 'without a user' do
    where(:with_gateway_token) { [true, false] }

    with_them do
      it 'answers for a guest' do
        token = gateway_token if with_gateway_token

        check({ auth_project: public_project.full_path, auth_project_access: 'public' }, token: token)
        expect(json_response).to eq('allowed' => true, 'authtype' => 'public')

        check({ auth_project: project.full_path, auth_project_access: 'public' }, token: token)
        expect(json_response).to eq('allowed' => false)

        check({ auth_access: 'external' }, token: token)
        expect(json_response).to eq('allowed' => false)
      end
    end
  end

  describe 'with a gateway token that names a user' do
    it 'answers for that user, with no more than their username' do
      check(developer_rule, token: gateway_token, about: developer.id)

      expect(json_response).to include('allowed' => true, 'authtype' => 'private')
      expect(json_response['user']).to eq('id' => developer.id, 'username' => developer.username)

      check(developer_rule, token: gateway_token, about: user.id)
      expect(json_response).to eq('allowed' => false)
    end

    it 'does not give away who is an admin' do
      %w[public guest developer].each do |level|
        check({ auth_project: project.id, auth_project_access: level }, token: gateway_token, about: admin.id)
        expect(json_response).to eq('allowed' => false)
      end
      check({ auth_group: group.id, auth_group_access: 'guest' }, token: gateway_token, about: admin.id)
      expect(json_response).to eq('allowed' => false)

      member_rule = { auth_project: project.id, auth_project_access: 'guest' }
      ['admin', { read: 'admin', write: 'normal' }].each do |account|
        project.add_guest(admin)
        check(member_rule.merge(auth_access: account), token: gateway_token, about: admin.id)
        expect(response).to have_gitlab_http_status(:forbidden)
      end
    end

    it 'lets in an admin who is a member' do
      project.add_developer(admin)
      check(developer_rule, token: gateway_token, about: admin.id)

      expect(json_response).to include('allowed' => true)
    end

    it 'denies users who are blocked or do not exist' do
      blocked = create(:user, :blocked, developer_of: project)

      [blocked.id, non_existing_record_id].each do |id|
        check(developer_rule, token: gateway_token, about: id)
        expect(json_response).to eq('allowed' => false)
      end
    end

    it 'never treats a malformed user as a guest' do
      ['', '0', '-1', 'abc', '12abc', '1 2'].each do |id|
        check({ auth_project_access: 'public' }, token: gateway_token, about: id)
        expect(response).to have_gitlab_http_status(:bad_request)
      end
    end

    it 'gives one answer for every target the token does not cover' do
      bodies = [
        { auth_project: public_project.full_path, auth_project_access: 'public' },
        { auth_project: 'no/such-project' },
        { auth_group: group.full_path, auth_project: public_project.full_path },
        { auth_access: 'normal' },
        {}
      ].map do |rules|
        check(rules, token: gateway_token, about: developer.id)
        expect(response).to have_gitlab_http_status(:forbidden)
        response.body
      end

      expect(bodies.uniq.size).to eq(1)
    end

    it 'covers a subgroup, but nothing that the bot itself cannot read' do
      nested = create(:project, :private, group: create(:group, :private, parent: group), developers: user)
      check({ auth_project: nested.id, auth_project_access: 'developer' }, token: gateway_token, about: user.id)
      expect(json_response).to include('allowed' => true)

      stranger = create(:user, :project_bot, bot_namespace: group)
      token = create(:personal_access_token, user: stranger, scopes: %w[oc_access_check])
      check(developer_rule, token: token, about: developer.id)
      expect(response).to have_gitlab_http_status(:forbidden)
    end

    it 'covers only the project of a project token' do
      project_bot = create(:user, :project_bot, bot_namespace: project.project_namespace, reporter_of: project)
      token = create(:personal_access_token, user: project_bot, scopes: %w[oc_access_check])

      check(developer_rule, token: token, about: developer.id)
      expect(json_response).to include('allowed' => true)

      check({ auth_project: create(:project, :private, group: group).full_path }, token: token, about: developer.id)
      expect(response).to have_gitlab_http_status(:forbidden)

      check({ auth_group: group.full_path }, token: token, about: developer.id)
      expect(response).to have_gitlab_http_status(:forbidden)
    end

    it 'refuses to name a user with any other credential' do
      [read_user_token(admin), create(:personal_access_token, user: bot, scopes: %w[read_api])].each do |token|
        check(developer_rule, token: token, about: developer.id)
        expect(response).to have_gitlab_http_status(:forbidden)
      end

      check(developer_rule, about: developer.id)
      expect(response).to have_gitlab_http_status(:forbidden)
    end
  end

  it "refuses the scope on a person's token and on an OAuth token" do
    check(developer_rule, token: create(:personal_access_token, user: developer, scopes: %w[api oc_access_check]))
    expect(response).to have_gitlab_http_status(:forbidden)

    token = create(:oauth_access_token, resource_owner: developer, scopes: 'oc_access_check')
    check(developer_rule, headers: { 'Authorization' => "Bearer #{token.plaintext_token}" })
    expect(response).to have_gitlab_http_status(:forbidden)
  end

  it 'works with a token made in the settings or with the API' do
    owner = create(:user, owner_of: group)
    sign_in(owner)

    [group_settings_access_tokens_path(group), project_settings_access_tokens_path(project)].each do |path|
      get path
      label = Nokogiri::HTML(response.body).at_css('label[for="resource_access_token_scopes_oc_access_check"]')
      expect(label.text).to include('Grants permission to check whether a user meets access rules')
    end
    sign_out(owner)

    post api("/groups/#{group.id}/access_tokens", personal_access_token: create(:personal_access_token, user: owner)),
      params: { name: 'gateway', scopes: ['oc_access_check'], access_level: 20, expires_at: 1.month.from_now.to_date }
    expect(response).to have_gitlab_http_status(:created)

    check(developer_rule, about: developer.id, headers: { 'Private-Token' => json_response['token'] })
    expect(json_response).to include('allowed' => true)
  end

  it 'gives a gateway token nothing else' do
    get api("/projects/#{project.id}"), headers: { 'Private-Token' => gateway_token.token }

    expect(response).to have_gitlab_http_status(:forbidden)
  end

  it 'refuses rules it would otherwise ignore' do
    [
      { auth_projet: project.full_path }, { auth_project: '' }, { auth_project_access: { reed: 'guest' } },
      { auth_project: [project.full_path] }
    ].each do |rules|
      check(rules)
      expect(response).to have_gitlab_http_status(:bad_request)
    end
  end

  it 'needs a method and does not take ID tokens' do
    get api('/oc/access_check'), params: developer_rule
    expect(response).to have_gitlab_http_status(:bad_request)

    check(developer_rule, token: gateway_token, headers: { 'X-Unfurl-Id-Token' => 'x' })
    expect(response).to have_gitlab_http_status(:bad_request)
  end

  it 'limits each gateway token on its own', :freeze_time, :clean_gitlab_redis_rate_limiting do
    other = create(:personal_access_token, user: bot, scopes: %w[oc_access_check])
    allow(Gitlab::ApplicationRateLimiter).to receive(:throttled_request?).and_call_original
    expect(Gitlab::ApplicationRateLimiter).to receive(:throttled_request?)
      .with(anything, bot, :oc_access_check, scope: { token: gateway_token.id }).and_return(true)

    check(developer_rule, token: gateway_token)
    expect(response).to have_gitlab_http_status(:too_many_requests)

    check(developer_rule, token: other)
    expect(response).to have_gitlab_http_status(:ok)
  end
end
