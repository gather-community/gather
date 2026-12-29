# frozen_string_literal: true

require "rails_helper"

describe Calendars::Rate do
  let(:t) { Time.zone.parse("2027-01-08 15:00") }

  describe "#quantity_for" do
    it "counts hours to two decimal places" do
      rate = build(:calendar_rate, charge_per: :hour)
      expect(rate.quantity_for(t, t + 90.minutes)).to eq(1.5)
      expect(rate.quantity_for(t, t + 20.minutes)).to eq(0.33)
    end

    it "counts the nights between the start and end dates" do
      rate = build(:calendar_rate, charge_per: :night)
      expect(rate.quantity_for(t, t + 2.days - 4.hours)).to eq(2)
      # An all-day booking from Friday to Sunday ends at 23:59:59 on Sunday.
      expect(rate.quantity_for(t.midnight, (t + 2.days).midnight + 1.day - 1.second)).to eq(2)
    end

    it "counts a booking that starts and ends on the same day as one night" do
      rate = build(:calendar_rate, charge_per: :night)
      expect(rate.quantity_for(t, t + 2.hours)).to eq(1)
    end

    it "counts a booking once" do
      rate = build(:calendar_rate, charge_per: :booking)
      expect(rate.quantity_for(t, t + 3.days)).to eq(1)
    end

    it "raises for a rate that doesn't charge" do
      expect { build(:calendar_rate, :off).quantity_for(t, t + 1.hour) }.to raise_error(/doesn't charge/)
    end
  end

  describe "#amount_for" do
    it "is the quantity times the rate, rounded to cents" do
      rate = build(:calendar_rate, charge_per: :hour, rate: "12.3456")
      expect(rate.amount_for(t, t + 90.minutes)).to eq(18.52)
    end
  end

  describe "history" do
    let(:calendar) { create(:calendar) }

    it "never changes a row" do
      rate = create(:calendar_rate, calendar: calendar)
      expect { rate.update!(rate: 20) }.to raise_error(/never change/)
    end

    it "finds the rate in effect at a time, which may be one that turned charging off" do
      first = Timecop.freeze(t - 10.days) { create(:calendar_rate, calendar: calendar) }
      off = Timecop.freeze(t - 5.days) { create(:calendar_rate, :off, calendar: calendar) }
      expect(calendar.charging_rate_at(t - 7.days)).to eq(first)
      expect(calendar.charging_rate_at(t - 11.days)).to be_nil
      expect(calendar.charging_rate_at(t)).to be_nil
      expect(calendar.current_rate).to eq(off)
      expect(calendar.charging_rate).to be_nil
    end
  end

  describe "constraints" do
    let(:calendar) { create(:calendar) }

    it "needs all of type, charge per and rate, or none of them" do
      expect { create(:calendar_rate, calendar: calendar, rate: nil) }
        .to raise_error(ActiveRecord::StatementInvalid, /calendar_rates_all_or_none/)
    end

    it "needs a positive rate" do
      expect { create(:calendar_rate, calendar: calendar, rate: 0) }
        .to raise_error(ActiveRecord::StatementInvalid, /calendar_rates_rate_positive/)
    end
  end
end
