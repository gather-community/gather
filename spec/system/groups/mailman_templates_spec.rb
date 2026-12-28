# frozen_string_literal: true

require "rails_helper"

describe "mailman templates" do
  # Not using any subdomain or authentication.

  context "matching list" do
    let!(:list) { create(:group_mailman_list, remote_id: "foo.example.com") }

    scenario do
      visit("/groups/mailman/templates/list:member:regular:footer/foo.example.com/en")
      expect(page).to have_content("To unsubscribe, uncheck this list on your Notifications page:")
      expect(page).to have_content("http://gatherdev.org:#{Settings.url.port}/notifications")
    end

    context "visiting group when logged in but with no subdomain" do
      let(:actor) { create(:user) }

      before do
        login_as(actor, scope: :user)
      end

      scenario "successfully redirects to page with subdomain" do
        with_env("STUB_MAILMAN" => {"entries" => []}.to_json) do
          visit("/groups/#{list.group_id}")
          expect(page).to have_content(list.group.name)
        end
      end

      scenario "notifications link from the footer redirects to the page with subdomain" do
        visit("/notifications")
        expect(page).to have_content("Choose which emails Gather sends you")
        expect(page).to have_current_path(%r{\Ahttp://#{actor.community.slug}\.}, url: true)
      end
    end
  end

  context "no matching list" do
    scenario do
      visit("/groups/mailman/templates/list:member:regular:footer/foo.example.com/en")
      expect(page).to have_content("To unsubscribe, uncheck this list on your Notifications page:")
      expect(page).to have_content("http://gatherdev.org:#{Settings.url.port}/notifications")
    end
  end
end
