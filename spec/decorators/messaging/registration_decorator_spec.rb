# frozen_string_literal: true

require "rails_helper"

describe Messaging::RegistrationDecorator do
  describe "#detail_rows" do
    it "lists the setup details with the setup form's labels, leaving out blank optional ones" do
      registration = build(:messaging_registration, community_website: nil, phone: "+16075551234").decorate
      rows = registration.detail_rows.to_h
      expect(rows.keys).to eq(["Legal Name", "Common Name", "Organization Type", "EIN", "Address",
        "Contact Email", "Contact Phone", "Message Prefix", "Requested Area Code"])
      expect(rows["Contact Phone"]).to eq("(607) 555-1234")
      expect(rows["Address"]).to include("<br>")
      expect(rows["Requested Area Code"]).to eq("607")
    end

    it "starts with the texting number once it's bought" do
      registration = build(:messaging_registration, status: "approved", phone_number: "+12055550100").decorate
      expect(registration.detail_rows.first).to eq(["Texting Number", "(205) 555-0100"])
    end
  end

  describe "#progress_note" do
    let(:paid) { Time.zone.parse("2026-12-01 12:00") }
    let(:verified) { Time.zone.parse("2026-12-02 12:00") }
    let(:approved) { Time.zone.parse("2026-12-20 12:00") }

    def notes(**attrs)
      registration = build(:messaging_registration, **attrs).decorate
      registration.progress_steps.map { |step| registration.progress_note(step) }
    end

    it "shows when each finished step was done, and the usual wait for the rest" do
      expect(notes(status: "campaign_pending", paid_at: paid, brand_verified_at: verified))
        .to eq(["Paid Dec 01 2026", "Verified Dec 02 2026", "Usually 1 to 3 weeks", "Usually a few minutes"])
      expect(notes(status: "approved", paid_at: paid, brand_verified_at: verified, approved_at: approved,
        number_ready_at: approved + 1.day))
        .to eq(["Paid Dec 01 2026", "Verified Dec 02 2026", "Approved Dec 20 2026", "Ready Dec 21 2026"])
    end

    it "shows the bank wait while payment is still clearing" do
      expect(notes(status: "awaiting_payment").first).to eq("Up to 4 business days")
    end

    it "shows no wait on the step that failed" do
      expect(notes(status: "failed", paid_at: paid, brand_identity_status: "UNVERIFIED")[1]).to be_nil
    end

    it "shows nothing for a finished step with no date recorded" do
      expect(notes(status: "campaign_pending", paid_at: paid, telnyx_campaign_id: "c1")[1]).to be_nil
    end
  end

  describe "#progress_steps" do
    def states(**attrs)
      build(:messaging_registration, **attrs).decorate.progress_steps.to_h { |s| [s.key, s.state] }
    end

    it "is on payment while it hasn't settled" do
      expect(states(status: "awaiting_payment")).to eq(
        payment: :current, brand: :upcoming, campaign: :upcoming, number: :upcoming
      )
    end

    it "moves to verification once paid, even before the brand is sent" do
      expect(states(status: "awaiting_payment", paid_at: Time.current)).to eq(
        payment: :done, brand: :current, campaign: :upcoming, number: :upcoming
      )
      expect(states(status: "brand_pending")[:brand]).to eq(:current)
    end

    it "is on carrier review once the campaign is submitted" do
      expect(states(status: "campaign_pending")).to eq(
        payment: :done, brand: :done, campaign: :current, number: :upcoming
      )
    end

    it "is on the number once carriers approve, until the number is linked" do
      expect(states(status: "number_pending")).to eq(
        payment: :done, brand: :done, campaign: :done, number: :current
      )
    end

    it "marks every step done once approved" do
      expect(states(status: "approved").values.uniq).to eq([:done])
    end

    it "shows a rejection on the brand step when the brand failed" do
      expect(states(status: "failed", brand_identity_status: "UNVERIFIED")).to eq(
        payment: :done, brand: :failed, campaign: :upcoming, number: :upcoming
      )
    end

    it "shows a rejection on carrier review once the brand was verified" do
      expect(states(status: "failed", telnyx_campaign_id: "C1")[:campaign]).to eq(:failed)
      # Telnyx refused the campaign outright, so there's no campaign ID, but the brand was verified.
      expect(states(status: "failed", brand_identity_status: "VERIFIED")).to eq(
        payment: :done, brand: :done, campaign: :failed, number: :upcoming
      )
    end
  end
end
