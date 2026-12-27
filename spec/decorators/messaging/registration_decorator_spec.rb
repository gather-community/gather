# frozen_string_literal: true

require "rails_helper"

describe Messaging::RegistrationDecorator do
  describe "#progress_steps" do
    def states(**attrs)
      build(:messaging_registration, **attrs).decorate.progress_steps.to_h { |s| [s.key, s.state] }
    end

    it "is on payment while it hasn't settled" do
      expect(states(status: "awaiting_payment")).to eq(
        payment: :current, brand: :upcoming, campaign: :upcoming, approved: :upcoming
      )
    end

    it "moves to verification once paid, even before the brand is sent" do
      expect(states(status: "awaiting_payment", paid_at: Time.current)).to eq(
        payment: :done, brand: :current, campaign: :upcoming, approved: :upcoming
      )
      expect(states(status: "brand_pending")[:brand]).to eq(:current)
    end

    it "is on carrier review once the campaign is submitted" do
      expect(states(status: "campaign_pending")).to eq(
        payment: :done, brand: :done, campaign: :current, approved: :upcoming
      )
    end

    it "marks every step done once approved" do
      expect(states(status: "approved").values.uniq).to eq([:done])
    end

    it "shows a rejection on the brand step when the brand failed" do
      expect(states(status: "failed", brand_identity_status: "UNVERIFIED")).to eq(
        payment: :done, brand: :failed, campaign: :upcoming, approved: :upcoming
      )
    end

    it "shows a rejection on carrier review once the brand was verified" do
      expect(states(status: "failed", telnyx_campaign_id: "C1")[:campaign]).to eq(:failed)
      # Telnyx refused the campaign outright, so there's no campaign ID, but the brand was verified.
      expect(states(status: "failed", brand_identity_status: "VERIFIED")).to eq(
        payment: :done, brand: :done, campaign: :failed, approved: :upcoming
      )
    end
  end
end
