# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementJob do
  include_context "jobs"

  let(:sender) { create(:super_admin, first_name: "Tom", last_name: "Smyth") }
  let!(:admin) { create(:admin) }
  let!(:other_cluster_admin) do
    with_tenant(create(:cluster)) { create(:admin, community: create(:community)) }
  end
  let!(:announcement) { create(:admin_announcement, sender: sender, status: :pending) }
  let(:client) { instance_double(SupportForum::Client) }
  subject(:job) { described_class.new(announcement.id) }

  before do
    allow(SupportForum::Client).to receive(:new).and_return(client)
    allow(client).to receive(:post_topic).and_return("https://forum.example.com/t/maintenance/42")
  end

  it "emails every admin, one message each, then posts to the forum" do
    perform_job

    expect(ActionMailer::Base.deliveries.map(&:to))
      .to contain_exactly([sender.email], [admin.email], [other_cluster_admin.email])
    expect(SupportForum::Client).to have_received(:new).with(test_mode: false)
    expect(client).to have_received(:post_topic)
      .with(user: sender, title: "Scheduled maintenance this weekend", raw: announcement.forum_body)
    announcement.reload
    expect(announcement).to be_sent
    expect(announcement.recipient_count).to eq(3)
    expect(announcement.sent_at).to be_present
    expect(announcement.forum_post_url).to eq("https://forum.example.com/t/maintenance/42")
  end

  context "in test mode" do
    let!(:announcement) { create(:admin_announcement, sender: sender, status: :pending, test_mode: true) }

    it "emails only the sender, with a marked subject, and posts to the Testing category" do
      perform_job
      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([[sender.email]])
      expect(ActionMailer::Base.deliveries.first.subject).to start_with("[TEST] ")
      expect(SupportForum::Client).to have_received(:new).with(test_mode: true)
      expect(client).to have_received(:post_topic)
        .with(user: sender, title: "[TEST] Scheduled maintenance this weekend", raw: announcement.forum_body)
      expect(announcement.reload).to be_sent
    end
  end

  context "when the forum post fails" do
    before { allow(client).to receive(:post_topic).and_raise(SupportForum::Error, "422: Title is too short") }

    it "keeps the emails as sent and records the error" do
      expect(Gather::ErrorReporter.instance).to receive(:report)
      perform_job
      announcement.reload
      expect(ActionMailer::Base.deliveries.size).to eq(3)
      expect(announcement).to be_sent_email_only
      expect(announcement.recipient_count).to eq(3)
      expect(announcement.error_message).to eq("Forum post failed: 422: Title is too short")
    end
  end

  context "when an email fails" do
    before do
      calls = 0
      allow_any_instance_of(Mail::Message).to receive(:deliver) do
        calls += 1
        raise Net::SMTPFatalError, "550 rejected" if calls == 2
      end
    end

    it "stops, marks the announcement as an error, and doesn't post to the forum" do
      expect(Gather::ErrorReporter.instance).to receive(:report)
      perform_job
      announcement.reload
      expect(announcement).to be_error
      expect(announcement.recipient_count).to eq(1)
      expect(announcement.error_message)
        .to match(/failed after 1 of 3 were sent: Net::SMTPFatalError: 550 rejected/)
      expect(client).not_to have_received(:post_topic)
    end
  end

  context "when the announcement isn't pending" do
    let!(:announcement) { create(:admin_announcement, sender: sender, status: :sent) }

    it "does nothing, so a repeated job can't send it twice" do
      perform_job
      expect(ActionMailer::Base.deliveries).to be_empty
      expect(client).not_to have_received(:post_topic)
    end
  end
end
