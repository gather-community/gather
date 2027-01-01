# frozen_string_literal: true

require "rails_helper"

describe "admin announcements" do
  include ActiveJob::TestHelper

  let!(:actor) { create(:super_admin, first_name: "Ada", last_name: "Lovelace", email: "ada@admin.test") }
  let!(:admin) { create(:admin) }
  let!(:cluster_admin) { create(:cluster_admin) }
  let(:client) { instance_double(SupportForum::Client, category_url: "https://forum.example.com/c/27") }

  before do
    allow(SupportForum::Client).to receive(:new).and_return(client)
    allow(client).to receive(:post_topic).and_return("https://forum.example.com/t/upgrade/42")
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "writing, previewing, changing and sending an announcement", js: true do
    visit(admin_announcements_path)
    expect(page).to have_content("No announcements have been sent yet.")
    click_link("Send")

    expect(page).to have_content("Announcements are emailed to the active Gather users with the roles you " \
      "choose below")
    expect(page).to have_link("Announcements category", href: "https://forum.example.com/c/27")
    # The admin roles are chosen by default, and each option shows how many people have it.
    expect(page).to have_checked_field("Super Admin (1)")
    expect(page).to have_checked_field("Cluster Admin (1)")
    expect(page).to have_checked_field("Admin (1)")
    expect(page).to have_unchecked_field("Biller (0)")
    expect(page).to have_content("The gray text is added below the body in the email.")

    # The gray box shows what the email adds for the chosen type, and switches with it.
    # Each type says whether people can turn it off.
    expect(page).to have_checked_field("Changes in Gather functionality that might affect you " \
      "(users can opt out)")
    expect(page).to have_unchecked_field("Important updates related to one of your Gather roles " \
      "(users can't opt out)")
    expect(page).to have_css(".announcement-footer-preview", visible: true,
      text: "turn them off in your notification settings")
    choose("Updates to privacy policy, terms of use, or other legal matters (users can't opt out)")
    expect(page).to have_css(".announcement-footer-preview", visible: true, text: "can't be turned off")
    expect(page).not_to have_css(".announcement-footer-preview", visible: true,
      text: "turn them off in your notification settings")

    click_button("Preview Message")
    expect(page).to have_content("can't be blank")

    fill_in("Subject", with: "Upgrade on Saturday")
    fill_in("Body", with: "We're upgrading Gather on Saturday morning.")
    click_button("Preview Message")

    expect(page).to have_title("Preview Announcement")
    within(".announcement-email") do
      expect(page).to have_content(Settings.email.from)
      expect(page).to have_content("Upgrade on Saturday")
      expect(page).to have_content("We're upgrading Gather on Saturday morning.")
      expect(page).to have_content("↳ Ada L. for the Gather team")
      expect(page)
        .to have_content("viewable on the support forum at [link to the forum post, added when sent]")
      expect(page).to have_content("can't be turned off")
      expect(page).to have_content("Gather notification settings: [each person's own link]")
      expect(page).to have_content("Updates to privacy policy, terms of use, or other legal matters")
    end

    click_link("Make Changes")
    expect(page).to have_field("Subject", with: "Upgrade on Saturday")
    fill_in("Subject", with: "Upgrade on Sunday")
    click_button("Preview Message")
    expect(page).to have_content("Upgrade on Sunday")

    expect(page).to have_content("3 people (Super Admin, Cluster Admin, Admin)")
    perform_enqueued_jobs do
      click_link("Send Announcement")
      expect(page).to have_content("Your announcement is being sent.")
    end

    expect(ActionMailer::Base.deliveries.map(&:to).flatten)
      .to contain_exactly(actor.email, admin.email, cluster_admin.email)
    expect(ActionMailer::Base.deliveries.map(&:subject).uniq).to eq(["Upgrade on Sunday"])
    expect(ActionMailer::Base.deliveries.first.body.encoded)
      .to include("viewable on the support forum at https://forum.example.com/t/upgrade/42")
    # Legal announcements are required, so there's no one-click unsubscribe.
    expect(ActionMailer::Base.deliveries.map { |m| m.header["List-Unsubscribe"] }).to all(be_nil)

    visit(admin_announcements_path)
    row = find("tr", text: "Upgrade on Sunday")
    expect(row).to have_css(".label-success.status-sent", text: "Sent")
    expect(row).to have_content("Ada Lovelace")

    click_link("Upgrade on Sunday")
    within(".announcement-email-headers") do
      expect(page).to have_content("Ada Lovelace")
      expect(page).to have_link("https://forum.example.com/t/upgrade/42")
    end
    # To sits between From and Subject, as in a mail reader.
    expect(find(".announcement-email-headers").text)
      .to match(/From:.+To:\s*3 people \(Super Admin, Cluster Admin, Admin\).+Subject:/m)
    expect(page).not_to have_link("Edit")
  end

  scenario "choosing who gets it" do
    create(:biller, email: "bill@example.com")
    visit(new_admin_announcement_path)
    uncheck("Super Admin (1)")
    uncheck("Cluster Admin (1)")
    uncheck("Admin (1)")
    click_button("Preview Message")
    expect(page).to have_content("can't be blank")

    check("Biller (1)")
    fill_in("Subject", with: "News for the billers")
    fill_in("Body", with: "Statements now show charges and credits separately.")
    click_button("Preview Message")
    expect(page).to have_content("1 person (Biller)")
    expect(Admin::Announcement.last.recipient_roles).to eq(%w[biller])
  end

  scenario "All users checks every role", js: true do
    roles = ["Super Admin (1)", "Cluster Admin (1)", "Admin (1)", "Biller (0)", "Wikiist (0)"]
    visit(new_admin_announcement_path)
    check("All users (3)")
    roles.each { |role| expect(page).to have_checked_field(role) }

    # Unchecking a role means it's no longer everyone.
    uncheck("Biller (0)")
    expect(page).to have_unchecked_field("All users (3)")
    expect(page).to have_checked_field("Admin (1)")

    check("All users (3)")
    uncheck("All users (3)")
    roles.each { |role| expect(page).to have_unchecked_field(role) }

    check("All users (3)")
    fill_in("Subject", with: "News for everyone")
    fill_in("Body", with: "Gather has a new look this week.")

    # A role update has to go to chosen roles.
    choose("Important updates related to one of your Gather roles (users can't opt out)")
    click_button("Preview Message")
    expect(page).to have_content("can't be All users for a role update. Choose the roles it's for.")
    choose("Changes in Gather functionality that might affect you (users can opt out)")

    click_button("Preview Message")
    expect(page).to have_content("3 people (All users)")
    expect(Admin::Announcement.last.recipient_roles).to eq(%w[all_users])

    # Coming back to the form shows every box checked, as it was left.
    click_link("Make Changes")
    expect(page).to have_checked_field("All users (3)")
    roles.each { |role| expect(page).to have_checked_field(role) }
  end

  scenario "test mode" do
    visit(new_admin_announcement_path)
    click_link("Test mode")

    expect(page).to have_content("Test mode: Email will actually go to your address only")
    expect(page).to have_content("Only you (ada@admin.test)")
    expect(page).not_to have_link("Test mode")
    # The [TEST] prefix sits in front of the box and isn't part of what's typed.
    expect(find(".admin_announcement_subject .input-group-addon")).to have_content("[TEST]")
    fill_in("Subject", with: "Trying out announcements")
    fill_in("Body", with: "This is only a test of the announcement form.")
    click_button("Preview Message")

    expect(page).to have_content("Test mode: Email will actually go to your address only")
    expect(page).to have_content("[TEST] Trying out announcements")
    announcement = Admin::Announcement.last
    expect(announcement).to be_test_mode
    expect(announcement.subject).to eq("Trying out announcements")

    click_link("Make Changes")
    expect(find(".admin_announcement_subject .input-group-addon")).to have_content("[TEST]")
    expect(page).to have_field("Subject", with: "Trying out announcements")
  end
end
