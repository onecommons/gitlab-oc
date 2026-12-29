# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Settings for anonymous credentials', feature_category: :system_access do
  let_it_be(:admin) { create(:admin) }
  let_it_be_with_refind(:wallet) do
    create(:oauth_application, owner: nil, scopes: 'cloud.unfurl.credential', confidential: false,
      redirect_uri: 'http://127.0.0.1/callback')
  end

  let(:settings) do
    { oc_credentials_enabled: true, oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'http://127.0.0.1:8791' }
  end

  before do
    stub_env('IN_MEMORY_APPLICATION_SETTINGS', 'false')
    ApplicationSetting.create_from_defaults
  end

  def save_settings(params)
    put api('/application/settings', admin, admin_mode: true), params: params
  end

  it 'is off by default, with both limits', :aggregate_failures do
    get api('/application/settings', admin, admin_mode: true)

    expect(json_response).to include('oc_credentials_enabled' => false, 'oc_credentials_daily_limit' => 10,
      'oc_credentials_yearly_replacements' => 2)
  end

  it 'can be turned on, off and changed', :aggregate_failures do
    save_settings(settings.merge(oc_credentials_daily_limit: 5, oc_credentials_yearly_replacements: 0))
    expect(response).to have_gitlab_http_status(:ok)
    expect(json_response).to include(settings.stringify_keys)
    expect(json_response).to include('oc_credentials_daily_limit' => 5, 'oc_credentials_yearly_replacements' => 0)

    save_settings(oc_credentials_enabled: false)
    expect(json_response['oc_credentials_enabled']).to be(false)
  end

  it 'needs the address of the service and a fitting application', :aggregate_failures do
    save_settings(settings.except(:oc_credentials_service_url))
    expect(response).to have_gitlab_http_status(:bad_request)

    save_settings(settings.merge(oc_credentials_application_uid: 'unknown'))
    expect(response).to have_gitlab_http_status(:bad_request)

    wallet.update!(trusted: true)
    save_settings(settings)
    expect(response).to have_gitlab_http_status(:bad_request)
  end

  it 'does not stop other settings from being saved once the application is gone', :aggregate_failures do
    save_settings(settings)
    wallet.destroy!

    [{ signup_enabled: false }, { oc_pairwise_minimum_account_age: 3 }].each do |other|
      save_settings(other)
      expect(response).to have_gitlab_http_status(:ok)
    end
  end

  it 'refuses limits out of range', :aggregate_failures do
    [{ oc_credentials_daily_limit: 0 }, { oc_credentials_daily_limit: 1001 },
      { oc_credentials_yearly_replacements: -1 }].each do |params|
      save_settings(params)
      expect(response).to have_gitlab_http_status(:bad_request)
    end
  end

  it 'can be removed for an earlier version, as the documentation says' do
    save_settings(settings)
    record = ApplicationSetting.current_without_cache
    others = record.oauth_settings.reject { |name, _| name.start_with?('oc_credentials_') }
    record.update_columns(oauth_settings: others)

    expect(ApplicationSetting.pick(:oauth_settings).keys.grep(/oc_credentials/)).to be_empty
  end
end
