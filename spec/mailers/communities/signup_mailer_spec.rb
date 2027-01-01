# frozen_string_literal: true

require "rails_helper"

describe Communities::SignupMailer do
  let(:reviewer) { create(:user) }
  let(:signup) { create(:communities_signup, :creating, reviewed_by: reviewer) }

  describe "approval_created" do
    subject(:mail) { described_class.approval_created(signup).deliver_now }

    it "sets the right recipient" do
      expect(mail.to).to eq([reviewer.email])
    end

    it "renders the subject" do
      expect(mail.subject).to eq("Community setup complete: #{signup.community_name}")
    end

    it "renders the community details and signup URL in the body" do
      expect(mail.body.encoded).to include(signup.community_name)
      expect(mail.body.encoded).to include(signup.slug)
      expect(mail.body.encoded).to include(signup.contact_email)
      expect(mail.body.encoded).to contain_apex_url("/admin/signups/#{signup.id}/review")
    end
  end

  describe "notify_approvers" do
    let(:signup) { create(:communities_signup) }
    let!(:approver) { create(:user).tap { |u| u.add_role(:new_community_approver) } }

    subject(:mail) { described_class.notify_approvers(signup).deliver_now }

    it "includes how the applicant heard about Gather" do
      signup.update!(referral_source: "A friend at Riverside Commons")
      expect(mail.body.encoded).to include("How They Heard About Us: A friend at Riverside Commons")
    end

    it "leaves the line out when the applicant didn't answer" do
      expect(mail.body.encoded).not_to include("How They Heard About Us")
    end
  end

  describe "approval_failed" do
    let(:signup) do
      create(:communities_signup, :creating, reviewed_by: reviewer, failure_message: "Something went wrong")
    end

    subject(:mail) { described_class.approval_failed(signup).deliver_now }

    it "sets the right recipient" do
      expect(mail.to).to eq([reviewer.email])
    end

    it "renders the subject" do
      expect(mail.subject).to eq("Community setup FAILED: #{signup.community_name}")
    end

    it "renders the error, community details, and signup URL in the body" do
      expect(mail.body.encoded).to include(signup.community_name)
      expect(mail.body.encoded).to include(signup.slug)
      expect(mail.body.encoded).to include(signup.contact_email)
      expect(mail.body.encoded).to include("Something went wrong")
      expect(mail.body.encoded).to contain_apex_url("/admin/signups/#{signup.id}/review")
    end
  end

  describe "application_denied" do
    let(:signup) { create(:communities_signup, :creating, reviewed_by: reviewer, locale: "de") }
    subject(:mail) { described_class.application_denied(signup).deliver_now }

    it "is in English while other languages are off" do
      expect(mail.subject).to eq("Regarding your Gather community application")
    end

    context "with the i18n feature flag on for everyone" do
      before { create(:feature_flag, name: "i18n", status: true) }

      it "is in the language the applicant chose" do
        expect(mail.subject).to eq("Zu deiner Bewerbung bei Gather")
      end
    end
  end
end
