# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Anonymous credentials in the admin settings', :enable_admin_mode, feature_category: :system_access do
  let_it_be(:admin) { create(:admin) }
  let_it_be(:wallet) do
    create(:oauth_application, owner: nil, scopes: 'cloud.unfurl.credential', confidential: false)
  end

  let(:values) do
    { oc_credentials_enabled: '1', oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'https://issuer.example:8791', oc_credentials_daily_limit: '7',
      oc_credentials_yearly_replacements: '1' }
  end

  before do
    stub_env('IN_MEMORY_APPLICATION_SETTINGS', 'false')
    ApplicationSetting.create_from_defaults
    sign_in(admin)
  end

  def submit(**changes)
    patch general_admin_application_settings_path, params: { application_setting: values.merge(changes) }
  end

  it 'saves every field of the form', :aggregate_failures do
    get general_admin_application_settings_path
    fields = Nokogiri::HTML(response.body).css('#oc-credentials-settings [name^="application_setting["]')
    expect(fields.pluck('name').uniq).to match_array(values.keys.map { |key| "application_setting[#{key}]" })

    submit
    expect(ApplicationSetting.current_without_cache).to have_attributes(
      oc_credentials_enabled: true, oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'https://issuer.example:8791', oc_credentials_daily_limit: 7,
      oc_credentials_yearly_replacements: 1
    )
  end

  it 'refuses an application that is not for wallets, and says why', :aggregate_failures do
    submit(oc_credentials_application_uid: create(:oauth_application).uid)

    expect(response.body).to include('must be the ID of an instance application')
    expect(ApplicationSetting.current_without_cache.oc_credentials_enabled).to be(false)
  end
end
