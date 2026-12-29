# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementDecorator do
  let(:sender) { build(:super_admin, email: "ada@admin.test") }

  describe "#status_label" do
    it "gives each status its own color" do
      expect(Admin::Announcement.statuses.keys.map(&:to_sym))
        .to match_array(described_class::STATUS_LABEL_CLASSES.keys)
      html = build(:admin_announcement, sender: sender, status: :error).decorate.status_label
      expect(html).to include("label label-danger").and include("Error")
    end
  end

  describe "#to_text" do
    it "counts the people and names the roles, or names the sender in test mode" do
      announcement = build(:admin_announcement, sender: sender)
      expect(announcement.decorate.to_text(45)).to eq("45 people (Super Admin, Cluster Admin, Admin)")
      expect(announcement.decorate.to_text(nil)).to eq("Super Admin, Cluster Admin, Admin")
      announcement.recipient_roles = [Admin::Announcement::ALL_USERS]
      expect(announcement.decorate.to_text(1)).to eq("1 person (All users)")
      expect(build(:admin_announcement, sender: sender, test_mode: true).decorate.to_text(1))
        .to eq("Only you (ada@admin.test), because this is test mode")
    end
  end

  describe "#recipient_role_options" do
    it "labels each option with its count" do
      counts = Admin::Announcement::RECIPIENT_ROLE_OPTIONS.index_with { 2 }.merge("admin" => 12)
      options = build(:admin_announcement, sender: sender).decorate.recipient_role_options(counts)
      expect(options.first).to eq(["All users (2)", "all_users"])
      expect(options).to include(["Admin (12)", "admin"])
    end
  end

  describe "#kind_options" do
    it "says for each kind whether people can opt out" do
      expect(build(:admin_announcement, sender: sender).decorate.kind_options).to eq([
        ["Changes in Gather functionality that might affect you (users can opt out)", "functionality"],
        ["Updates to privacy policy, terms of use, or other legal matters (users can't opt out)", "legal"],
        ["Important updates related to one of your Gather roles (users can't opt out)", "role_updates"]
      ])
    end
  end

  describe "#footer_preview" do
    it "shows what the email adds for each kind, without changing the announcement" do
      announcement = build(:admin_announcement, sender: sender)
      decorated = announcement.decorate
      expect(decorated.footer_preview("functionality"))
        .to include("turn them off in your notification settings")
      legal = decorated.footer_preview("legal")
      expect(legal).to include("can't be turned off")
      expect(legal).to end_with("Gather notification settings: [each person's own link]")
      expect(announcement.kind).to eq("functionality")
    end
  end
end
