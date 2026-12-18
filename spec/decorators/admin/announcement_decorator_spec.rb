# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementDecorator do
  let(:sender) { build(:super_admin, email: "ada@admin.test") }

  describe "#status_label" do
    it "gives each status its own color" do
      expect(Admin::Announcement.statuses.keys.map(&:to_sym))
        .to match_array(described_class::STATUS_LABEL_CLASSES.keys)
      html = build(:admin_announcement, sender: sender, status: :sent_email_only).decorate.status_label
      expect(html).to include("label label-warning").and include("Sent email only")
    end
  end

  describe "#to_text" do
    it "counts the admins, or names the sender in test mode" do
      expect(build(:admin_announcement, sender: sender).decorate.to_text(45)).to eq("45 admins")
      expect(build(:admin_announcement, sender: sender, test_mode: true).decorate.to_text(1))
        .to eq("Only you (ada@admin.test), because this is test mode")
    end
  end
end
