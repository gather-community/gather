# frozen_string_literal: true

# Chrome 158 rejects the "*" origin that Capybara 3.40.0 passes to Storage.clearDataForOrigin at the end of
# every ChromeDriver#reset!, failing every system spec in teardown with
#   invalid argument: * is not a valid URL
# (https://github.com/teamcapybara/capybara/issues/2865). Chrome 157 and earlier took "*" as every origin.
#
# This mirrors the fix proposed upstream (https://github.com/teamcapybara/capybara/pull/2868): keep trying
# "*" so older Chrome behaves as before, and when it's rejected, clear all cookies plus the local storage of
# the page being reset. Chrome has no command to clear local storage for every origin, so other origins
# visited during a spec keep theirs.
#
# Delete this file once Capybara ships a fix.
unless Capybara::VERSION == "3.40.0"
  raise "Capybara is now #{Capybara::VERSION}. If it fixes issue 2865 (Chrome 158 rejecting the '*' " \
    "origin), delete #{__FILE__}. If not, check that its copy of reset! still matches Capybara's " \
    "and update the version."
end

require "capybara/selenium/driver"

module ChromeStorageReset
  # Capybara's ChromeDriver#reset!, with the final Storage.clearDataForOrigin call replaced.
  def reset!
    return unless @browser

    switch_to_window(window_handles.first)
    window_handles.slice(1..).each { |win| close_window(win) }
    return super if chromedriver_version < 73

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      origin = current_origin
      clear_storage unless uniform_storage_clear?
      @browser.navigate.to("about:blank")
      wait_for_empty_page(timer)
    rescue *unhandled_alert_errors
      accept_unhandled_reset_alert
      retry
    end

    clear_browser_data(origin)
  end

  private

  def clear_browser_data(origin)
    execute_cdp("Storage.clearDataForOrigin", origin: "*", storageTypes: storage_types_to_clear)
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    execute_cdp("Network.clearBrowserCookies")
    return unless origin && clear_all_storage?
    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
  end

  def current_origin
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
