# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementMailer do
  let(:sender) { create(:super_admin, first_name: "Tom", last_name: "Smyth") }
  let(:recipient) { create(:admin, locale: "fr") }
  let(:announcement) {
    create(:admin_announcement, sender: sender, subject: "Upgrade on Saturday", body: "Hello.",
      forum_post_url: "https://forum.example.com/t/upgrade/42")
  }
  subject(:mail) { described_class.with(recipient: recipient).functionality(announcement).deliver_now }

  it "sends the announcement to the one person, in English" do
    expect(mail.to).to eq([recipient.email])
    expect(mail.from).to eq(["noreply@gatherdev.org"])
    expect(mail.subject).to eq("Upgrade on Saturday")
    body = mail.body.encoded
    expect(body).to include("Hello.")
    expect(body).to include("↳ Tom S. for the Gather team\n\n-- \n\n")
    expect(body).to include("viewable on the support forum at https://forum.example.com/t/upgrade/42")
    expect(body).to include("turn them off in your notification settings")
  end

  it "is a configurable notification, with a settings link and a one-click unsubscribe" do
    # The settings link follows the announcement's own footer, with no second "-- " line.
    expect(mail.body.encoded)
      .to include("turn them off in your notification settings.\n\nGather notification settings: ")
    expect(mail.body.encoded.scan(/^-- $/).size).to eq(1)
    expect(mail.header["List-Unsubscribe"]).to be_present
  end

  it "prefixes the subject in test mode" do
    announcement.update!(test_mode: true)
    expect(mail.subject).to eq("[TEST] Upgrade on Saturday")
  end

  context "for a legal announcement" do
    subject(:mail) { described_class.with(recipient: recipient).legal(announcement).deliver_now }

    before { announcement.update!(kind: "legal") }

    it "is required, so it has a settings link but no unsubscribe" do
      body = mail.body.encoded
      expect(body).to include("can't be turned off")
      expect(body).to include("Gather notification settings: ")
      expect(mail.header["List-Unsubscribe"]).to be_nil
    end
  end

  context "for a role updates announcement" do
    subject(:mail) { described_class.with(recipient: recipient).role_updates(announcement).deliver_now }

    before { announcement.update!(kind: "role_updates") }

    it "says which of the recipient's roles it's for, and is required, so it has no unsubscribe" do
      body = mail.body.encoded
      expect(body).to include("because you hold the Admin role for #{recipient.community.name} on Gather.")
      expect(body).to include("Important updates related to your Gather roles can't be turned off. We " \
        "make every effort to send them sparingly.")
      expect(body).to include("Gather notification settings: ")
      expect(mail.header["List-Unsubscribe"]).to be_nil
    end
  end
end
