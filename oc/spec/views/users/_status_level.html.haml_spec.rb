# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'users/_status_level.html.haml', feature_category: :user_profile do
  let(:deployer) { build_stubbed(:user, :external) }
  let(:developer) { build_stubbed(:user) }
  let(:admin) { build_stubbed(:admin) }

  def render_profile(of:, viewer:)
    assign(:user, of)
    allow(view).to receive(:current_user).and_return(viewer)
    render partial: 'users/status_level'
  end

  it 'shows the owner their interface and where to change it', :aggregate_failures do
    render_profile(of: deployer, viewer: deployer)

    expect(rendered).to have_text('User Interface: Deploy applications')
    expect(rendered).to have_link('Change', href: user_settings_profile_path)
  end

  it 'shows an administrator their interface, not their role' do
    render_profile(of: admin, viewer: admin)

    expect(rendered).to have_text('User Interface: Develop applications')
  end

  it 'shows nothing to anyone else, since it reveals whether an account is external', :aggregate_failures do
    render_profile(of: deployer, viewer: developer)
    expect(rendered).to be_blank

    render_profile(of: deployer, viewer: nil)
    expect(rendered).to be_blank

    render_profile(of: developer, viewer: admin)
    expect(rendered).to be_blank
  end
end
