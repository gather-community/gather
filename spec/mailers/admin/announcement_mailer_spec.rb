# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementMailer do
  let(:sender) { create(:super_admin, first_name: "Tom", last_name: "Smyth") }
  let(:recipient) { create(:admin, locale: "fr") }
  let(:announcement) {
    create(:admin_announcement, sender: sender, subject: "Upgrade on Saturday", body: "Hello.",
      forum_post_url: "https://forum.example.com/t/upgrade/42")
  }
  subject(:mail) { described_class.with(recipient: recipient).announcement(announcement).deliver_now }

  it "sends the announcement to the one admin, in English" do
    expect(mail.to).to eq([recipient.email])
    expect(mail.from).to eq(["noreply@gatherdev.org"])
    expect(mail.subject).to eq("Upgrade on Saturday")
    body = mail.body.encoded
    expect(body).to include("Hello.")
    expect(body).to include("-- Tom S. for the Gather team")
    expect(body).to include("viewable on the support forum at https://forum.example.com/t/upgrade/42")
    expect(body).to include("cannot be opted out of")
  end

  it "has no notification settings footer or unsubscribe header" do
    expect(mail.body.encoded).not_to include("Gather notification settings")
    expect(mail.header["List-Unsubscribe"]).to be_nil
  end

  it "prefixes the subject in test mode" do
    announcement.update!(test_mode: true)
    expect(mail.subject).to eq("[TEST] Upgrade on Saturday")
  end
end
