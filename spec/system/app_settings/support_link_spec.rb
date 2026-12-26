# frozen_string_literal: true

require "rails_helper"

describe "settings page support link" do
  let(:actor) { create(:admin) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "the custom fields hint links to the support forum" do
    visit("/settings/edit")
    within(".community_settings_people_user_custom_fields_spec, [class*='user_custom_fields_spec']",
      match: :first) do
      expect(page).to have_link("Gather support", href: "https://support.forum.gather.coop")
    end
  end
end
