# frozen_string_literal: true

require "rails_helper"

describe Messaging::RegistrationMailer do
  let(:community) { Defaults.community }
  let!(:admin) { create(:user, community: community).tap { |u| u.add_role(:admin, community) } }
  let(:admins) { [admin] }

  describe "approved" do
    let(:registration) do
      create(:messaging_registration, community: community, status: "approved", phone_number: "+12055550100")
    end
    subject(:mail) { described_class.with(recipient: admins).approved(registration, admins).deliver_now }

    it "tells the admins the number and links to the settings" do
      expect(mail.to).to eq([admin.email])
      expect(mail.subject).to eq("Texting is ready for #{community.name}")
      expect(mail.body.encoded).to include("Your texting number: (205) 555-0100")
      expect(mail.body.encoded).to include("/messaging/settings")
    end
  end

  describe "failed" do
    let(:registration) do
      create(:messaging_registration, community: community, status: "failed",
        failure_reason: "Opt-in unclear")
    end
    subject(:mail) { described_class.with(recipient: admins).failed(registration, admins).deliver_now }

    it "gives the reason and points to support" do
      expect(mail.subject).to eq("Texting setup for #{community.name} wasn't approved")
      expect(mail.body.encoded).to include("The reason they gave: Opt-in unclear")
      expect(mail.body.encoded).to include(Settings.support_url)
    end
  end
end
