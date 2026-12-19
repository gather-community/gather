# frozen_string_literal: true

require "rails_helper"

describe Admin::Announcement do
  let(:sender) { create(:super_admin, first_name: "Tom", last_name: "Smyth") }
  let(:announcement) {
    create(:admin_announcement, sender: sender, subject: "Big news for admins", body: "Hello admins.\n\n")
  }

  describe ".signature_for" do
    it "is the first name and last initial" do
      expect(described_class.signature_for(sender)).to eq("Tom S.")
    end
  end

  describe "#email_body" do
    it "has the body, the signature, the forum link and the opt-out note" do
      announcement.forum_post_url = "https://forum.example.com/t/big-news/42"
      expect(announcement.email_body).to eq(<<~TEXT.chomp)
        Hello admins.

        -- Tom S. for the Gather team

        This announcement is viewable on the support forum at https://forum.example.com/t/big-news/42

        You are receiving this message because you are a Gather admin. These messages contain essential information about the app and cannot be opted out of. Thank you for your attention.
      TEXT
    end

    it "says where the link will go before there's a forum post" do
      expect(announcement.email_body)
        .to include("viewable on the support forum at [link to the forum post, added when sent]")
    end
  end

  describe "#forum_body" do
    it "has the body and signature but not the opt-out note" do
      expect(announcement.forum_body).to eq("Hello admins.\n\n-- Tom S. for the Gather team")
    end
  end

  describe "#full_subject" do
    it "is the subject, prefixed in test mode" do
      expect(announcement.full_subject).to eq("Big news for admins")
      announcement.test_mode = true
      expect(announcement.full_subject).to eq("[TEST] Big news for admins")
    end
  end

  describe "#recipients" do
    let!(:admin) { create(:admin) }
    let!(:cluster_admin) { create(:cluster_admin) }
    let!(:inactive_admin) { create(:admin, :inactive) }
    let!(:fake_admin) { create(:admin, fake: true) }
    let!(:member) { create(:user) }
    let!(:biller) { create(:biller) }
    let!(:other_cluster_admin) do
      with_tenant(create(:cluster)) { create(:admin, community: create(:community)) }
    end

    it "includes active, real admins of every kind in every cluster" do
      expect(announcement.recipients).to contain_exactly(sender, admin, cluster_admin, other_cluster_admin)
    end

    it "is only the sender in test mode" do
      announcement.test_mode = true
      expect(announcement.recipients).to eq([sender])
    end
  end
end
