# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementForm do
  let(:sender) { create(:super_admin, first_name: "Ada", last_name: "Lovelace") }
  let(:permitted) { [:subject, :body, :kind, :test_mode, {recipient_roles: []}] }
  let(:params) {
    {subject: "  Upgrade on Saturday  ", body: "We're upgrading the servers on Saturday.\n\n  ",
     test_mode: "1"}
  }

  it "saves a draft with the sender's signature, normalizing the text" do
    form = described_class.new(sender: sender, params: params, permitted: permitted)
    expect(form.save).to be(true)
    announcement = form.announcement.reload
    expect(announcement).to be_draft
    expect(announcement).to be_test_mode
    expect(announcement.subject).to eq("Upgrade on Saturday")
    expect(announcement.body).to eq("We're upgrading the servers on Saturday.")
    expect(announcement.signature).to eq("Ada L.")
    expect(announcement.sender).to eq(sender)
  end

  it "requires a subject and body" do
    form = described_class.new(sender: sender, params: {subject: "", body: " "}, permitted: permitted)
    expect(form.save).to be(false)
    expect(form.errors[:subject]).to include("can't be blank")
    expect(form.errors[:body]).to include("can't be blank")
  end

  it "rejects a subject or body the forum would refuse as too short" do
    form = described_class.new(sender: sender, params: {subject: "Hi", body: "Short"}, permitted: permitted)
    expect(form.save).to be(false)
    expect(form.errors[:subject].first).to match(/too short/)
    expect(form.errors[:body].first).to match(/too short/)
  end

  it "ignores attributes that aren't permitted" do
    announcement = create(:admin_announcement, sender: sender)
    form = described_class.new(announcement: announcement, params: params, permitted: %i[subject body])
    expect(form.save).to be(true)
    expect(announcement.reload).not_to be_test_mode
  end

  describe "recipients and kind" do
    let(:base) { {subject: "Upgrade on Saturday", body: "We're upgrading the servers on Saturday."} }

    def save_with(extra)
      form = described_class.new(sender: sender, params: base.merge(extra), permitted: permitted)
      [form.save, form]
    end

    it "defaults to the admin roles and a functionality announcement" do
      form = described_class.new(sender: sender)
      expect(form.recipient_roles).to eq(%w[super_admin cluster_admin admin])
      expect(form.kind).to eq("functionality")
    end

    it "saves the chosen roles and kind, dropping blanks and unknown values" do
      saved, form = save_with(recipient_roles: ["", "biller", "bogus"], kind: "legal")
      expect(saved).to be(true)
      expect(form.announcement.reload.recipient_roles).to eq(%w[biller])
      expect(form.announcement).to be_kind_legal
    end

    it "keeps only all users when it's chosen with other roles" do
      _, form = save_with(recipient_roles: ["", "admin", "all_users"])
      expect(form.announcement.reload.recipient_roles).to eq(%w[all_users])
    end

    it "ignores an unknown kind instead of raising" do
      _, form = save_with(kind: "bogus")
      expect(form.kind).to eq("functionality")
    end

    it "requires at least one role, except in test mode" do
      saved, form = save_with(recipient_roles: [""])
      expect(saved).to be(false)
      expect(form.errors[:recipient_roles]).to include("can't be blank")
      saved, = save_with(recipient_roles: [""], test_mode: "1")
      expect(saved).to be(true)
    end

    it "won't send a role update to all users" do
      saved, form = save_with(recipient_roles: ["all_users"], kind: "role_updates")
      expect(saved).to be(false)
      expect(form.errors[:recipient_roles])
        .to include("can't be All users for a role update. Choose the roles it's for.")
      saved, = save_with(recipient_roles: ["admin", "biller"], kind: "role_updates")
      expect(saved).to be(true)
    end
  end
end
