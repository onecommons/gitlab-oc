# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Minimum account age in the Admin area', :enable_admin_mode, feature_category: :system_access do
  let(:field) do
    get general_admin_application_settings_path
    Nokogiri::HTML(response.body).at_css('#application_setting_oc_pairwise_minimum_account_age')
  end

  before do
    stub_env('IN_MEMORY_APPLICATION_SETTINGS', 'false')
    ApplicationSetting.create_from_defaults
    sign_in(create(:admin))
  end

  def save(days)
    patch general_admin_application_settings_path,
      params: { application_setting: { oc_pairwise_minimum_account_age: days } }
  end

  it 'shows the default, in a form that saves it', :aggregate_failures do
    expect(field['value']).to eq('1')
    expect(field['name']).to eq('application_setting[oc_pairwise_minimum_account_age]')
    expect(field.ancestors('form').first['action']).to start_with(general_admin_application_settings_path)
  end

  it 'saves the number of days', :aggregate_failures do
    save('7')

    expect(response).to have_gitlab_http_status(:redirect)
    expect(ApplicationSetting.current_without_cache.oc_pairwise_minimum_account_age).to eq(7)
    expect(field['value']).to eq('7')
  end

  it 'keeps the old number when the new one is not allowed' do
    expect { save('366') }.not_to change { ApplicationSetting.current_without_cache.oc_pairwise_minimum_account_age }
  end
end
