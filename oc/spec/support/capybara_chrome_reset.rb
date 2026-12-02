# frozen_string_literal: true

require 'uri'
require 'capybara/selenium/driver'

module OC
  # Chrome 158 rejects the '*' origin Capybara 3.40's reset! ends by clearing
  # storage with (teamcapybara/capybara#2865), failing every example's teardown.
  # Clear all cookies and the last page's origin instead; drop once Capybara ships a fix.
  module CapybaraChromeReset
    def reset!
      origin = last_page_origin
      super
    rescue ::Selenium::WebDriver::Error::InvalidArgumentError => e
      raise unless e.message.include?('* is not a valid URL')

      execute_cdp('Network.clearBrowserCookies')
      types = storage_types_to_clear.split(',') - ['cookies']
      execute_cdp('Storage.clearDataForOrigin', origin: origin, storageTypes: types.join(',')) if origin && types.any?
    end

    private

    # Not `browser`, which would start one just to reset it.
    def last_page_origin
      url = @browser&.current_url # rubocop:disable Gitlab/ModuleWithInstanceVariables -- Capybara's, read only
      uri = URI.parse(url.to_s)
      uri.origin if uri.is_a?(URI::HTTP)
    rescue StandardError
      nil
    end
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(OC::CapybaraChromeReset)
