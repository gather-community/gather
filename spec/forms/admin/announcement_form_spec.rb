# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementForm do
  let(:sender) { create(:super_admin, first_name: "Ada", last_name: "Lovelace") }
  let(:permitted) { %i[subject body test_mode] }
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
end
