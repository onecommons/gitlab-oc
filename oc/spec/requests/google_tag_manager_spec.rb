# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Google Tag Manager on the sign-in pages', :with_current_organization, feature_category: :system_access do
  def expect_no_container
    get new_user_session_path

    expect(response).to have_gitlab_http_status(:ok)
    expect(response.body).not_to include('googletagmanager.com')
  end

  context 'with a container ID' do
    before do
      stub_config(extra: { google_tag_manager_nonce_id: 'GTM-TEST123' })
    end

    it 'loads the container on sign-in and sign-up' do
      [new_user_session_path, new_user_registration_path].each do |path|
        get path

        expect(response.body).to include("'dataLayer','GTM-TEST123'")
        expect(response.body).to include('https://www.googletagmanager.com/ns.html?id=GTM-TEST123')
      end
    end

    it 'sets the consent defaults before the container loads' do
      get new_user_session_path

      body = response.body
      expect(body.index("analytics_storage:'denied'")).to be < body.index("'dataLayer','GTM-TEST123'")
    end
  end

  context 'without one' do
    before do
      stub_config(extra: {})
    end

    it 'renders neither part' do
      expect_no_container
    end
  end

  context 'with an ID that is not a container ID' do
    before do
      stub_config(extra: { google_tag_manager_nonce_id: "GTM-1');alert(1);//" })
    end

    it 'renders neither part' do
      expect_no_container
    end
  end
end
