# frozen_string_literal: true

require "rails_helper"

describe SystemStatus do
  describe "#mail_up?" do
    subject(:mail_up) { described_class.new.mail_up? }

    around do |example|
      Timecop.freeze(Time.zone.parse("2026-12-01 22:00")) { example.run }
    end

    context "with no test mail received yet" do
      it { is_expected.to be(false) }
    end

    context "with the last test mail sent under an hour ago" do
      before { create(:mail_test_run, mail_sent_at: 59.minutes.ago) }

      it { is_expected.to be(true) }
    end

    context "with the last test mail sent over an hour ago" do
      before { create(:mail_test_run, mail_sent_at: 61.minutes.ago) }

      it { is_expected.to be(false) }
    end
  end
end
