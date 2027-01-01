# frozen_string_literal: true

require "rails_helper"

describe Communities::SignupForm do
  let(:params) { attributes_for(:communities_signup).merge(referral_source: referral_source) }
  subject(:form) { described_class.new(params: params) }

  context "with no referral source" do
    let(:referral_source) { "  " }

    it "is valid and saves nil" do
      expect(form.save).to be(true)
      expect(form.signup.reload.referral_source).to be_nil
    end
  end

  context "with a referral source" do
    let(:referral_source) { "  A friend at Riverside Commons " }

    it "saves it stripped" do
      expect(form.save).to be(true)
      expect(form.signup.reload.referral_source).to eq("A friend at Riverside Commons")
    end
  end

  context "with a referral source that is too long" do
    let(:referral_source) { "x" * (Communities::Signup::REFERRAL_SOURCE_MAX_LENGTH + 1) }

    it "is invalid" do
      expect(form).not_to be_valid
      expect(form.errors[:referral_source]).to be_present
    end
  end
end
