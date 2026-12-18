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

    expect(page).to have_content("Announcements are sent to all active Gather users with an Admin role.")
    expect(page).to have_link("Announcements category", href: "https://forum.example.com/c/27")
    expect(page).to have_content("3 admins")
    expect(page).to have_content("A signature including your name will be added")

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
      expect(page).to have_content("-- Ada L. for the Gather team")
      expect(page)
        .to have_content("viewable on the support forum at [link to the forum post, added when sent]")
      expect(page).to have_content("cannot be opted out of")
    end

    click_link("Make Changes")
    expect(page).to have_field("Subject", with: "Upgrade on Saturday")
    fill_in("Subject", with: "Upgrade on Sunday")
    click_button("Preview Message")
    expect(page).to have_content("Upgrade on Sunday")

    expect(page).to have_content("3 admins")
    perform_enqueued_jobs do
      click_link("Send Announcement")
      expect(page).to have_content("Your announcement is being sent.")
    end

    expect(ActionMailer::Base.deliveries.map(&:to).flatten)
      .to contain_exactly(actor.email, admin.email, cluster_admin.email)
    expect(ActionMailer::Base.deliveries.map(&:subject).uniq).to eq(["Upgrade on Sunday"])
    expect(ActionMailer::Base.deliveries.first.body.encoded)
      .to include("viewable on the support forum at https://forum.example.com/t/upgrade/42")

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
    expect(find(".announcement-email-headers").text).to match(/From:.+To:\s*3 admins.+Subject:/m)
    expect(page).not_to have_link("Edit")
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
