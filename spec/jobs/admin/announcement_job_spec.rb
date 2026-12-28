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

  it "posts to the forum, then emails every admin, one message each, with a link to the post" do
    # The post has to exist before any email goes out, since the emails link to it.
    allow(client).to receive(:post_topic) do
      expect(ActionMailer::Base.deliveries).to be_empty
      "https://forum.example.com/t/maintenance/42"
    end

    perform_job

    expect(ActionMailer::Base.deliveries.map(&:to))
      .to contain_exactly([sender.email], [admin.email], [other_cluster_admin.email])
    expect(ActionMailer::Base.deliveries.map { |m| m.body.encoded })
      .to all(include("viewable on the support forum at https://forum.example.com/t/maintenance/42"))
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

  context "for a legal announcement" do
    let!(:announcement) { create(:admin_announcement, sender: sender, status: :pending, kind: "legal") }

    it "sends the required kind of email, which can't be unsubscribed from" do
      perform_job
      expect(ActionMailer::Base.deliveries.size).to eq(3)
      expect(ActionMailer::Base.deliveries.map { |m| m.header["List-Unsubscribe"] }).to all(be_nil)
      expect(announcement.reload).to be_sent
    end
  end

  context "when someone turned off functionality announcements" do
    before do
      admin.set_notification_pref(:gather_functionality, false)
      admin.save!
    end

    it "leaves them out" do
      perform_job
      expect(ActionMailer::Base.deliveries.map(&:to)).to contain_exactly([sender.email],
        [other_cluster_admin.email])
      expect(announcement.reload.recipient_count).to eq(2)
    end
  end

  context "when the forum post fails" do
    before { allow(client).to receive(:post_topic).and_raise(SupportForum::Error, "422: Title is too short") }

    it "sends no emails and records the error" do
      expect(Gather::ErrorReporter.instance).to receive(:report)
      perform_job
      announcement.reload
      expect(ActionMailer::Base.deliveries).to be_empty
      expect(announcement).to be_error
      expect(announcement.recipient_count).to be_nil
      expect(announcement.sent_at).to be_nil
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

    it "reports it and keeps sending to everyone else, noting the failure" do
      expect(Gather::ErrorReporter.instance).to receive(:report).once
      perform_job
      announcement.reload
      expect(announcement).to be_sent
      expect(announcement.sent_at).to be_present
      expect(announcement.recipient_count).to eq(2)
      expect(announcement.error_message)
        .to match(/\A1 of 3 emails failed, to \S+@\S+: Net::SMTPFatalError: 550 rejected\z/)
      expect(announcement.forum_post_url).to eq("https://forum.example.com/t/maintenance/42")
    end
  end

  context "when every email fails" do
    before do
      allow_any_instance_of(Mail::Message).to receive(:deliver).and_raise(Net::SMTPFatalError, "550 rejected")
    end

    it "marks the announcement as an error, since the mail setup is probably broken" do
      expect(Gather::ErrorReporter.instance).to receive(:report).exactly(3).times
      perform_job
      announcement.reload
      expect(announcement).to be_error
      expect(announcement.sent_at).to be_nil
      expect(announcement.recipient_count).to eq(0)
      expect(announcement.error_message).to start_with("3 of 3 emails failed. The first, to ")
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
