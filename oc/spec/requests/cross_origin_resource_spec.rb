# frozen_string_literal: true

require 'spec_helper'

# A page on another site can't read these answers, but it can tell whether they failed.
RSpec.describe 'Requests that other sites make without CORS', feature_category: :system_access do
  using RSpec::Parameterized::TableSyntax

  let_it_be(:user) { create(:user, :with_namespace) }
  let_it_be_with_reload(:group) { create(:group, :private, developers: user) }
  let_it_be_with_reload(:project) { create(:project, :private, :repository, developers: user) }

  before do
    # Not in let_it_be: uploaded files are removed after each example
    [group, project].each { |resource| resource.update!(avatar: fixture_file_upload('spec/fixtures/dk.png')) }
  end

  def paths
    ["/#{project.full_path}", "/groups/#{group.full_path}/-/group_members", project.avatar.url, group.avatar.url,
      project_raw_path(project, 'master/files/images/logo-black.png'),
      "/api/v4/projects/#{project.id}", "/api/v4/projects/#{project.id}/avatar", "/api/v4/user"]
  end

  def answers(site: 'cross-site', mode: 'no-cors', dest: 'empty')
    paths.index_with do |path|
      get path, headers: { 'Sec-Fetch-Site' => site, 'Sec-Fetch-Mode' => mode, 'Sec-Fetch-Dest' => dest }

      [response.status, response.headers['Location'], response.headers['Cross-Origin-Resource-Policy']]
    end
  end

  # @note Sends a real cookie, which sign_in does not
  def log_in
    post user_session_path, params: { user: { login: user.username, password: user.password } }
    get '/api/v4/user'
    expect(response).to have_gitlab_http_status(:ok)
  end

  where(:site, :mode, :dest) do
    'cross-site' | 'no-cors'  | 'empty'
    'cross-site' | 'no-cors'  | 'image'
    'same-site'  | 'no-cors'  | 'empty'
    'cross-site' | 'navigate' | 'object'
    'cross-site' | 'navigate' | 'iframe'
    'same-site'  | 'navigate' | 'frame'
  end

  with_them do
    it 'get the same answer for a member as for a visitor who is signed out' do
      signed_out = answers(site: site, mode: mode, dest: dest)
      log_in

      expect(answers(site: site, mode: mode, dest: dest)).to eq(signed_out)
    end
  end

  it 'leave the visitor signed in' do
    log_in
    answers
    expect(response.headers['Set-Cookie']).to be_nil

    get '/api/v4/user'
    expect(json_response['id']).to eq(user.id)
  end

  it 'do not include links, or what the site itself requests', :aggregate_failures do
    log_in

    [
      { site: 'cross-site', mode: 'navigate', dest: 'document' },
      { site: 'same-origin', mode: 'no-cors', dest: 'image' },
      { site: 'none', mode: 'navigate', dest: 'document' }
    ].each do |request|
      expect(answers(**request).values.map(&:first)).to all(eq(200)), request.to_s
    end
  end
end
