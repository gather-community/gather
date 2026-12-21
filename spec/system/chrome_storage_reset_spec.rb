# frozen_string_literal: true

require "rails_helper"

# Checks the fallback in spec/support/config/06_chrome_storage_reset.rb. The rejection of the "*" origin is
# stubbed, so the fallback runs on every Chrome version, not only 158+.
describe "resetting Chrome between specs", js: true do
  let(:actor) { create(:user) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "clears cookies and local storage when Chrome rejects the '*' origin" do
    visit("/")
    expect(page).to have_css("#navs")
    expect(page.driver.browser.manage.all_cookies).not_to be_empty
    execute_script("localStorage.setItem('reset-check', 'x')")

    # CI runs Chrome itself, so Capybara extends its driver with ChromeDriver. Our local Selenium container
    # reports itself as chrome_headless_shell, which Capybara doesn't recognize, so extend it here.
    unless page.driver.is_a?(Capybara::Selenium::Driver::ChromeDriver)
      page.driver.extend(Capybara::Selenium::Driver::ChromeDriver)
    end
    allow(page.driver).to receive(:execute_cdp).and_wrap_original do |method, cmd, params = {}|
      if params[:origin] == "*"
        raise Selenium::WebDriver::Error::InvalidArgumentError, "invalid argument: * is not a valid URL"
      end
      method.call(cmd, params)
    end
    Capybara.reset_sessions!

    expect(page.driver).to have_received(:execute_cdp).with("Network.clearBrowserCookies")
    visit("/404.html") # A static page on the same origin, so we can read its local storage.
    expect(evaluate_script("localStorage.getItem('reset-check')")).to be_nil
    expect(page.driver.browser.manage.all_cookies).to be_empty
    visit("/")
    expect(page).to have_link("Sign in with Password") # Signed out.
  end
end
