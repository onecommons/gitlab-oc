# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'The brand bar on signed-out pages', :with_current_organization, feature_category: :system_access do
  def brand_bars
    Nokogiri::HTML(response.body).css('header.navbar-empty')
  end

  it 'appears once on the sign-in page, whose layout has none' do
    get new_user_session_path

    expect(brand_bars.size).to eq(1)
  end

  it 'appears once on the passkey page, whose layout has its own' do
    post users_passkeys_sign_in_path

    expect(response).to have_gitlab_http_status(:ok)
    expect(brand_bars.size).to eq(1)
  end
end
