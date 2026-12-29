# frozen_string_literal: true

require "rails_helper"

describe "notification preferences", js: true do
  let(:actor) { create(:user) }
  let!(:garden) { create(:group, name: "Garden", joiners: [actor]) }
  let!(:garden_list) { create(:group_mailman_list, group: garden, name: "garden") }
  let!(:other) { create(:group, name: "Other") }
  let!(:other_list) { create(:group_mailman_list, group: other, name: "other") }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "turning a notification off and back on" do
    visit(notification_preferences_path)

    expect(page).to have_checked_field("Reminders for my meal shifts")
    expect(page).to have_checked_field("Reminders when a payment is due")
    expect(page).to have_checked_field("Messages and cancellation notices from a meal team", disabled: true)
    expect(page).not_to have_content("Warnings that my community may be deleted")
    # Announcements from the Gather team, in their own section: everyone gets them, and only the
    # functionality ones can be turned off. There's no Community section, and role updates are only for
    # people with a role.
    expect(page).to have_css("h3", text: "Gather")
    expect(page).not_to have_css("h3", text: "Community")
    expect(page).not_to have_content("Important updates related to one of your Gather roles")
    expect(page).to have_checked_field("Changes in Gather functionality that might affect you")
    expect(page).to have_checked_field("Updates to privacy policy, terms of use, or other legal matters",
      disabled: true)

    uncheck("Reminders for my meal shifts")
    click_button("Save")
    expect(page).to have_success_alert("Your notification preferences have been saved.")
    expect(page).to have_unchecked_field("Reminders for my meal shifts")
    expect(page).to have_checked_field("Reminders for my jobs")
    expect(actor.reload.notification_prefs).to eq("meal_role_reminder" => {"email" => false})

    # Reload so the first save's success alert is gone. Otherwise the alert check below could
    # match it before the second save finishes.
    visit(notification_preferences_path)
    expect(page).not_to have_css(".alert-success")
    check("Reminders for my meal shifts")
    click_button("Save")
    expect(page).to have_success_alert("Your notification preferences have been saved.")
    expect(actor.reload.notification_prefs).to eq({})
  end

  scenario "unsubscribing from and resubscribing to email lists" do
    everybody = create(:group, name: "Everybody", availability: "everybody")
    everybody_list = create(:group_mailman_list, group: everybody, name: "everybody")

    visit(notification_preferences_path)
    expect(find("tr", text: "Garden")).to have_link("Garden", href: groups_group_path(garden))
    expect(page).not_to have_content("Other")
    expect(page).to have_checked_field("Get email from Garden")
    expect(page).to have_checked_field("Get email from Everybody")

    uncheck("Get email from Garden")
    uncheck("Get email from Everybody")
    click_button("Save")
    expect(page).to have_success_alert("Your notification preferences have been saved.")
    expect(page).to have_unchecked_field("Get email from Garden")
    expect(page).to have_unchecked_field("Get email from Everybody")
    expect(garden_list.opted_out?(actor)).to be(true)
    expect(everybody_list.opted_out?(actor)).to be(true)

    visit(notification_preferences_path)
    expect(page).not_to have_css(".alert-success")
    check("Get email from Garden")
    click_button("Save")
    expect(page).to have_success_alert("Your notification preferences have been saved.")
    expect(page).to have_checked_field("Get email from Garden")
    expect(page).to have_unchecked_field("Get email from Everybody")
    expect(garden_list.opted_out?(actor)).to be(false)
    expect(everybody_list.opted_out?(actor)).to be(true)
  end

  context "as admin" do
    let(:actor) { create(:admin) }

    scenario "shows role updates as essential, linking to the Roles page" do
      visit(notification_preferences_path)
      expect(page).to have_checked_field("Important updates related to one of your Gather roles",
        disabled: true)
      expect(page).to have_link("roles", href: roles_path)
    end
  end
end
