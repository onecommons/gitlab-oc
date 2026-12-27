# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'error pages', feature_category: :navigation do
  before do
    assign(:provider, 'Google')
    assign(:error, 'Email has already been taken')
  end

  {
    'access_denied' => '403',
    'encoding' => '500',
    'expired_sent_notification' => '404',
    'git_not_found' => '404',
    'not_found' => '404',
    'omniauth_error' => '422',
    'precondition_failed' => '412',
    'request_conflict' => '409',
    'service_unavailable' => '503'
  }.each do |page, code|
    it "brands #{page}", :aggregate_failures do
      render template: "errors/#{page}", locals: { message: 'The reason' }

      expect(rendered).to have_css('.oc-error-code[aria-hidden=true]', text: code)
      expect(rendered).to have_css('.oc-error-logo img[alt="Unfurl Cloud"]')
      expect(rendered).not_to include('GitLab')
      expect(rendered).to have_link('support@onecommons.org') unless page == 'expired_sent_notification'
    end
  end
end
