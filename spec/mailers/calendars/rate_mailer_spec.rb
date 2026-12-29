# frozen_string_literal: true

require "rails_helper"

describe Calendars::RateMailer do
  let(:calendar) { create(:calendar, name: "Guest Room", allow_overlap: true) }
  let(:type) { create(:transaction_type, :with_unit, label: "Guest Stay") }
  let(:user) { create(:user) }
  let(:events) do
    [create(:event, name: "Grandma visits", calendar: calendar, creator: user,
      recurrence_rule: IceCube::Rule.weekly.to_hash)]
  end
  let(:mail) { described_class.with(recipient: user).rate_change(rate, events).deliver_now }
  let(:body) { mail.body.encoded }

  context "when the rate changes" do
    let!(:old_rate) { Timecop.freeze(-1.day) { create(:calendar_rate, calendar: calendar, type: type, rate: 15) } }
    let(:rate) { create(:calendar_rate, calendar: calendar, type: type, rate: 20) }

    it "gives the old and new rates and lists the series" do
      expect(mail.to).to eq([user.email])
      expect(mail.subject).to eq("The rate for Guest Room has changed")
      expect(body).to include("has changed from $15.00 per night (Guest Stay) to $20.00 per night (Guest Stay)")
      expect(body).to include("This affects your repeating booking:")
      expect(body).to include("- Grandma visits")
      expect(body).to include("charged at the rate in effect when it starts")
    end
  end

  context "when charging starts" do
    let(:rate) { create(:calendar_rate, calendar: calendar, type: type, rate: 15) }

    it "gives the new rate" do
      expect(body).to include("Bookings on Guest Room are now charged at $15.00 per night (Guest Stay).")
    end
  end

  context "when charging stops" do
    let!(:old_rate) { Timecop.freeze(-1.day) { create(:calendar_rate, calendar: calendar, type: type) } }
    let(:rate) { create(:calendar_rate, :off, calendar: calendar) }

    it "says so" do
      expect(body).to include("Bookings on Guest Room are no longer charged.")
      expect(body).not_to include("rate in effect")
    end
  end

  it "is in the recipient's language" do
    create(:feature_flag, name: "i18n", status: true)
    user.update!(locale: "fr")
    rate = create(:calendar_rate, calendar: calendar, type: type, rate: 15)
    mail = described_class.with(recipient: user).rate_change(rate, events).deliver_now
    expect(mail.subject).to eq("Le tarif de Guest Room a changé")
  end
end
