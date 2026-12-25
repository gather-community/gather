# frozen_string_literal: true

require "rails_helper"

describe "announcements request" do
  include ActiveJob::TestHelper

  let!(:actor) { create(:super_admin) }

  before { use_apex_domain }

  # One forbidden request per example: a second request after one that raised wasn't authorized again.
  context "as a cluster admin" do
    before { sign_in(create(:cluster_admin)) }

    it "can't list announcements" do
      expect { get admin_announcements_path }.to raise_error(Pundit::NotAuthorizedError)
    end

    it "can't create one" do
      expect { post admin_announcements_path, params: {admin_announcement: {subject: "Hello there admins"}} }
        .to raise_error(Pundit::NotAuthorizedError)
    end
  end

  context "as a super admin" do
    before { sign_in(actor) }

    it "saves a draft and redirects to its preview" do
      post admin_announcements_path,
        params: {admin_announcement: {subject: "Hello there admins", body: "A body that is long enough.",
                                      test_mode: "1"}}
      announcement = Admin::Announcement.last
      expect(response).to redirect_to(preview_admin_announcement_path(announcement))
      expect(announcement).to be_draft
      expect(announcement).to be_test_mode
      expect(announcement.sender).to eq(actor)
    end

    it "saves the chosen roles and kind" do
      post admin_announcements_path,
        params: {admin_announcement: {subject: "Hello there admins", body: "A body that is long enough.",
                                      kind: "legal", recipient_roles: ["", "biller", "admin"]}}
      announcement = Admin::Announcement.last
      expect(announcement.recipient_roles).to eq(%w[biller admin])
      expect(announcement).to be_kind_legal
    end

    it "doesn't let test mode change after the draft is created" do
      announcement = create(:admin_announcement, sender: actor)
      patch admin_announcement_path(announcement),
        params: {admin_announcement: {subject: "A changed subject", test_mode: "1"}}
      expect(announcement.reload.subject).to eq("A changed subject")
      expect(announcement).not_to be_test_mode
    end

    it "queues the job when sending a draft" do
      announcement = create(:admin_announcement, sender: actor)
      expect { post deliver_admin_announcement_path(announcement) }
        .to have_enqueued_job(Admin::AnnouncementJob).with(announcement.id)
      expect(announcement.reload).to be_pending
      expect(response).to redirect_to(admin_announcement_path(announcement))
    end

    it "won't send one that has already been sent" do
      announcement = create(:admin_announcement, sender: actor, status: :sent)
      expect { post deliver_admin_announcement_path(announcement) }.to raise_error(Pundit::NotAuthorizedError)
      expect(announcement.reload).to be_sent
    end

    it "won't edit one that has already been sent" do
      announcement = create(:admin_announcement, sender: actor, status: :sent)
      expect { get edit_admin_announcement_path(announcement) }.to raise_error(Pundit::NotAuthorizedError)
    end
  end
end
