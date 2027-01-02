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
    it "has the body, the signature, the forum link and why the person is getting it" do
      announcement.forum_post_url = "https://forum.example.com/t/big-news/42"
      # The "-- " line, with its trailing space, marks where the footer starts.
      expect(announcement.email_body).to eq(
        "Hello admins.\n\n" \
        "↳ Tom S. for the Gather team\n\n" \
        "-- \n\n" \
        "This announcement is viewable on the support forum at https://forum.example.com/t/big-news/42\n\n" \
        "You are receiving this message because you have a Gather account. To stop receiving " \
        "announcements about changes in Gather functionality, turn them off in your notification settings."
      )
    end

    it "says legal notices can't be turned off" do
      announcement.kind = "legal"
      expect(announcement.email_body).to end_with("Notices about our privacy policy, terms of use, and " \
        "other legal matters can't be turned off. We make every effort to send them sparingly.")
    end

    context "for role updates" do
      let(:community) { create(:community, name: "Touchstone Cohousing") }
      let(:user) { create(:user, community: community) }

      before do
        announcement.kind = "role_updates"
        announcement.recipient_roles = %w[admin calendar_coordinator biller]
      end

      it "has placeholders for the roles and community when there's no recipient" do
        expect(announcement.email_body).to end_with("because you hold [the person's roles] for " \
          "[their community] on Gather. Important updates related to your Gather roles can't be turned " \
          "off. We make every effort to send them sparingly.")
      end

      it "names the chosen roles the recipient holds, and their community" do
        user.add_role(:calendar_coordinator)
        user.add_role(:admin)
        user.add_role(:photographer)
        expect(announcement.email_body(user)).to end_with("because you hold the Admin and Calendar " \
          "Coordinator roles for Touchstone Cohousing on Gather. Important updates related to your Gather " \
          "roles can't be turned off. We make every effort to send them sparingly.")
      end

      it "names a single role" do
        user.add_role(:biller)
        expect(announcement.email_body(user))
          .to include("because you hold the Biller role for Touchstone Cohousing on Gather.")
      end

      it "names every role the sender has in test mode, whatever roles were chosen" do
        announcement.test_mode = true
        user.add_role(:wikiist)
        expect(announcement.email_body(user)).to include("because you hold the Wikiist role for")
      end

      it "raises for a recipient with none of the chosen roles" do
        expect { announcement.email_body(user) }.to raise_error(ArgumentError, /none of announcement/)
      end
    end

    it "says where the link will go before there's a forum post" do
      expect(announcement.email_body)
        .to include("viewable on the support forum at [link to the forum post, added when sent]")
    end
  end

  describe "role updates to all users" do
    it "are refused by the database" do
      announcement.update_columns(kind: "role_updates", recipient_roles: %w[admin])
      expect { announcement.update_columns(recipient_roles: [described_class::ALL_USERS]) }
        .to raise_error(ActiveRecord::StatementInvalid, /admin_announcements_role_updates_roles/)
    end
  end

  describe "#settings_footer_preview" do
    it "shows the settings link the mailer layout adds, with a placeholder for each person's link" do
      expect(announcement.settings_footer_preview)
        .to eq("Gather notification settings: [each person's own link]")
    end
  end

  describe "#notification_kind" do
    it "matches the kind of announcement" do
      expect(announcement.notification_kind).to eq(:gather_functionality)
      announcement.kind = "legal"
      expect(announcement.notification_kind).to eq(:gather_legal)
      announcement.kind = "role_updates"
      expect(announcement.notification_kind).to eq(:role_updates)
    end
  end

  describe "#forum_body" do
    it "has the body and signature but not the opt-out note" do
      expect(announcement.forum_body).to eq("Hello admins.\n\n↳ Tom S. for the Gather team")
    end
  end

  describe "#full_subject" do
    it "is the subject, prefixed in test mode" do
      expect(announcement.full_subject).to eq("Big news for admins")
      announcement.test_mode = true
      expect(announcement.full_subject).to eq("[TEST] Big news for admins")
    end
  end

  describe ".recipient_role_counts" do
    let!(:admin) { create(:admin) }
    let!(:inactive_admin) { create(:admin, :inactive) }

    it "counts active, real users for each option" do
      counts = described_class.recipient_role_counts
      expect(counts.keys).to eq(described_class::RECIPIENT_ROLE_OPTIONS)
      expect(counts["admin"]).to eq(1)
      expect(counts["biller"]).to eq(0)
      expect(counts[described_class::ALL_USERS]).to eq(User.active.real.non_placeholder.count)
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

    it "includes only the chosen roles" do
      announcement.recipient_roles = %w[biller]
      expect(announcement.recipients).to eq([biller])
    end

    it "includes every active, real user for all users" do
      announcement.recipient_roles = [described_class::ALL_USERS]
      expect(announcement.recipients)
        .to contain_exactly(sender, admin, cluster_admin, other_cluster_admin, member, biller)
    end

    it "leaves out people who turned off functionality announcements, but not legal ones" do
      admin.set_notification_pref(:gather_functionality, false)
      admin.save!
      expect(announcement.recipients).not_to include(admin)
      announcement.kind = "legal"
      expect(announcement.recipients).to include(admin)
    end

    context "with a deactivated community" do
      let(:deactivated_cmty) { create(:community, deactivated_at: Time.current) }
      let!(:deactivated_cmty_admin) { create(:admin, community: deactivated_cmty) }
      let!(:deactivated_cmty_member) { create(:user, community: deactivated_cmty) }

      it "leaves out its users, for every kind of announcement" do
        described_class.kinds.each_key do |kind|
          announcement.kind = kind
          expect(announcement.recipients).not_to include(deactivated_cmty_admin), kind
        end
        announcement.recipient_roles = [described_class::ALL_USERS]
        expect(announcement.recipients).not_to include(deactivated_cmty_member)
      end

      it "leaves them out of the counts" do
        expect(described_class.recipient_role_counts["admin"]).to eq(2) # admin and other_cluster_admin
      end
    end

    it "is only the sender in test mode" do
      announcement.test_mode = true
      expect(announcement.recipients).to eq([sender])
    end
  end
end
