# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Machine environments', feature_category: :continuous_delivery do
  let_it_be_with_reload(:project) { create(:project, :private) }
  let_it_be(:maintainer) { create(:user, maintainer_of: project) }
  let_it_be(:developer) { create(:user, developer_of: project) }

  let(:content) { "DB_PASSWORD='p$a\"ss #1'\nEMPTY=\n" }
  let(:path) { "/projects/#{project.id}/oc/machine_environments/production.my-blog" }
  let(:credential) { SecureRandom.urlsafe_base64(32) }
  let(:record) { OC::Environments::MachineEnvironment.find_by!(project: project) }

  def publish(user = maintainer, text: content, **options)
    put api(path, user, **options), params: { content: text }
  end

  def enrollment_token
    post api("#{path}/enrollment_token", maintainer)
    json_response['token']
  end

  def enroll(token, with: credential)
    post api('/oc/machine_environment'),
      headers: { 'Content-Type' => 'application/json', 'X-Unfurl-Enrollment-Token' => token,
                 'X-Unfurl-Machine-Credential' => with }
  end

  def fetch(with: credential, **headers)
    get api('/oc/machine_environment'), headers: { 'X-Unfurl-Machine-Credential' => with, **headers }.compact
  end

  it 'gives the machine what the deployment published', :aggregate_failures do
    publish
    expect(response).to have_gitlab_http_status(:ok)
    expect(json_response).to match('name' => 'production.my-blog', 'version' => be_present,
      'updated_at' => be_present, 'enrolled_at' => nil)

    enroll(enrollment_token)
    expect(response).to have_gitlab_http_status(:no_content)

    fetch
    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to eq(content)
    expect(response.media_type).to eq('text/plain')
    expect(response.headers['Cache-Control']).to eq('private, no-store')
  end

  it 'sends the content again only when it changed', :aggregate_failures do
    publish
    enroll(enrollment_token)
    fetch
    etag = response.headers['ETag']

    fetch('If-None-Match': etag)
    expect(response).to have_gitlab_http_status(:not_modified)
    expect(response.body).to be_empty

    publish(text: "DB_PASSWORD='changed'\n")
    fetch('If-None-Match': etag)
    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).to eq("DB_PASSWORD='changed'\n")
  end

  it 'does not tell users whether they published the same content again', :aggregate_failures do
    publish
    before = json_response
    travel(1.minute) { publish }

    expect(json_response['version']).to be_present
    expect(json_response['version']).not_to eq(before['version'])
    expect(json_response['updated_at']).not_to eq(before['updated_at'])
  end

  it 'refuses the machine once the environment is deleted', :aggregate_failures do
    publish
    enroll(enrollment_token)
    delete api(path, maintainer)
    expect(response).to have_gitlab_http_status(:no_content)

    fetch
    expect(response).to have_gitlab_http_status(:unauthorized)
  end

  it 'refuses anyone without a valid credential or enrollment token', :aggregate_failures do
    publish
    token = enrollment_token
    enroll(token)

    [nil, '', 'wrong', token].each do |wrong|
      fetch(with: wrong)
      expect(response).to have_gitlab_http_status(:unauthorized)
      enroll(wrong || '', with: SecureRandom.urlsafe_base64(32))
      expect(response).to have_gitlab_http_status(:unauthorized)
    end

    get api('/oc/machine_environment', maintainer)
    expect(response).to have_gitlab_http_status(:unauthorized)
  end

  it 'never returns the content, or the token again, to users', :aggregate_failures do
    publish
    token = enrollment_token
    get api(path, maintainer)

    expect(response).to have_gitlab_http_status(:ok)
    expect(json_response.keys).to match_array(%w[name version updated_at enrolled_at])
    expect(response.body).not_to include(token)
  end

  it 'allows only users who can manage CI/CD variables', :aggregate_failures do
    publish
    { developer => :forbidden, create(:user) => :not_found, nil => :unauthorized }.each do |user, status|
      publish(user, text: 'theirs')
      expect(response).to have_gitlab_http_status(status)
      get api(path, user)
      expect(response).to have_gitlab_http_status(status)
      post api("#{path}/enrollment_token", user)
      expect(response).to have_gitlab_http_status(status)
      delete api(path, user)
      expect(response).to have_gitlab_http_status(status)
    end

    expect(record.content).to eq(content)
  end

  it "keeps projects apart that use the same name", :aggregate_failures do
    publish
    other = create(:oc_machine_environment, name: 'production.my-blog', content: 'theirs',
      project: create(:project, maintainers: maintainer))
    other_path = "/projects/#{other.project_id}/oc/machine_environments/production.my-blog"

    get api(other_path, maintainer)
    expect(json_response['version']).to eq(other.version)
    post api("#{other_path}/enrollment_token", maintainer)
    enroll(json_response['token'])
    fetch
    expect(response.body).to eq('theirs')

    delete api(other_path, maintainer)
    expect(record.content).to eq(content)
  end

  it 'lets a granular token create an enrollment token only if it can read, too', :aggregate_failures do
    publish
    boundary = ::Authz::Boundary.for(project)
    { %i[update_variable] => :forbidden, %i[read_variable update_variable] => :created }.each do |permissions, status|
      token = create(:granular_pat, user: maintainer, boundary: boundary, permissions: permissions)
      post api("#{path}/enrollment_token", personal_access_token: token)
      expect(response).to have_gitlab_http_status(status)
    end
  end

  it 'lets access be ended when CI/CD variables cannot be changed', :aggregate_failures do
    publish
    enroll(enrollment_token)
    project.update!(archived: true)
    publish
    expect(response).to have_gitlab_http_status(:forbidden)

    delete api(path, developer)
    expect(response).to have_gitlab_http_status(:forbidden)
    delete api(path, maintainer)
    expect(response).to have_gitlab_http_status(:no_content)
    fetch
    expect(response).to have_gitlab_http_status(:unauthorized)
  end

  it 'refuses machines while the deletion of the project is scheduled', :aggregate_failures do
    publish
    enroll(enrollment_token)
    delete api("/projects/#{project.id}", create(:user, owner_of: project))
    expect(project.reload).not_to be_pending_delete

    fetch
    expect(response).to have_gitlab_http_status(:unauthorized)
  end

  it 'refuses a token that can only read' do
    publish(personal_access_token: create(:personal_access_token, user: maintainer, scopes: %w[read_api]))

    expect(response).to have_gitlab_http_status(:forbidden)
  end

  it 'refuses bad names and content that is too large', :aggregate_failures do
    put api("/projects/#{project.id}/oc/machine_environments/a%20b", maintainer), params: { content: content }
    expect(response).to have_gitlab_http_status(:bad_request)

    publish(text: 'a' * (OC::Environments::MachineEnvironment::MAX_CONTENT_SIZE + 1))
    expect(response).to have_gitlab_http_status(:bad_request)
  end

  it 'limits the requests with one secret, not those of others', :freeze_time, :clean_gitlab_redis_rate_limiting,
    :aggregate_failures do
    { -> { fetch } => -> { fetch(with: 'other') }, -> { enroll('a') } => -> { enroll('b') } }.each do |mine, theirs|
      30.times { mine.call }
      expect(response).to have_gitlab_http_status(:unauthorized)
      mine.call
      expect(response).to have_gitlab_http_status(:too_many_requests)
      theirs.call
      expect(response).to have_gitlab_http_status(:unauthorized)
    end
  end

  it 'keeps the secrets of machines out of error reports' do
    headers = { 'X-Unfurl-Enrollment-Token' => 'a', 'X-Unfurl-Machine-Credential' => 'b' }
    filter = ActiveSupport::ParameterFilter.new(Gitlab::ErrorTracking::Processor::SanitizerProcessor::SANITIZED_HTTP_HEADERS)

    expect(filter.filter(headers).values).to all(eq('[FILTERED]'))
  end

  it 'keeps the content out of the logs' do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    expect(filter.filter('content' => content)).to eq('content' => '[FILTERED]')
  end
end
