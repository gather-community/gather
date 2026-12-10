# frozen_string_literal: true

require "rails_helper"

describe SystemStatus do
  describe "#mail_up?" do
    subject(:mail_up) { described_class.new.mail_up? }

    let(:eastern) { Time.find_zone("America/New_York") }
    let(:now) { eastern.parse("2026-12-01 14:00") }

    around do |example|
      Timecop.freeze(now) { example.run }
    end

    context "with no test mail received yet" do
      it { is_expected.to be(false) }
    end

    context "with the last test mail sent under four hours ago" do
      before { create(:mail_test_run, mail_sent_at: 3.hours.ago - 59.minutes) }

      it { is_expected.to be(true) }
    end

    context "with the last test mail sent over four hours ago" do
      before { create(:mail_test_run, mail_sent_at: 4.hours.ago - 1.minute) }

      context "during the day" do
        it { is_expected.to be(false) }
      end

      context "just before quiet hours start at 10pm Eastern" do
        let(:now) { eastern.parse("2026-12-01 21:59") }

        it { is_expected.to be(false) }
      end

      context "just after quiet hours start at 10pm Eastern" do
        let(:now) { eastern.parse("2026-12-01 22:00") }

        it { is_expected.to be(true) }
      end

      context "just before quiet hours end at 8am Eastern" do
        let(:now) { eastern.parse("2026-12-02 07:59") }

        it { is_expected.to be(true) }
      end

      context "just after quiet hours end at 8am Eastern" do
        let(:now) { eastern.parse("2026-12-02 08:00") }

        it { is_expected.to be(false) }
      end

      context "during summer time, at 7:30am Eastern (11:30 UTC)" do
        let(:now) { eastern.parse("2026-07-01 07:30") }

        it { is_expected.to be(true) }
      end
    end
  end
end
