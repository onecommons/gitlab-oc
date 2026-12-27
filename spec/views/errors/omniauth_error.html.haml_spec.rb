# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'errors/omniauth_error', feature_category: :system_access do
  # OC Change: the fork's page names its support address
  let(:provider) { FFaker::Product.brand }
  let(:error) { FFaker::Lorem.sentence }

  before do
    assign(:provider, provider)
    assign(:error, error)
  end

  it 'renders template', :aggregate_failures do
    render

    expect(rendered).to have_content(provider)
    expect(rendered).to have_content(error)
    expect(rendered).to have_link(_('Sign in'))
    expect(rendered).to have_link(_('Recover password'))
    expect(rendered).to have_content(
      'If you are unable to sign in or recover your password, contact support@onecommons.org.'
    )
  end

  context 'when password authentication is disabled for web and git' do
    before do
      stub_application_setting(
        password_authentication_enabled_for_web: false,
        password_authentication_enabled_for_git: false
      )
    end

    it 'does not offer password recovery', :aggregate_failures do
      render

      expect(rendered).to have_no_link(_('Recover password'))
      expect(rendered).to have_no_content(
        'If you are unable to sign in or recover your password, contact support@onecommons.org.'
      )
      expect(rendered).to have_content('If you are unable to sign in, contact support@onecommons.org.')
      expect(rendered).to have_link(_('Sign in'))
    end
  end

  context 'when password authentication is disabled for web but enabled for git' do
    before do
      stub_application_setting(
        password_authentication_enabled_for_web: false,
        password_authentication_enabled_for_git: true
      )
    end

    it 'still offers password recovery', :aggregate_failures do
      render

      expect(rendered).to have_link(_('Recover password'))
      expect(rendered).to have_content(
        'If you are unable to sign in or recover your password, contact support@onecommons.org.'
      )
    end
  end
end
