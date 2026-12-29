# frozen_string_literal: true

require "rails_helper"

describe Calendars::EventChargeJob do
  include_context "jobs"

  # Friday 3pm.
  let(:t0) { Time.zone.parse("2027-01-08 15:00") }
  let(:calendar) { create(:calendar, name: "Guest Room", allow_overlap: true) }
  let(:type) { create(:transaction_type, :with_unit, label: "Guest Stay") }
  let(:creator) { create(:user) }

  def set_rate(rate, at:, charge_per: :night)
    Timecop.freeze(at) do
      if rate
        create(:calendar_rate, calendar: calendar, type: type, charge_per: charge_per, rate: rate)
      else
        create(:calendar_rate, :off, calendar: calendar)
      end
    end
  end

  def book(starts_at:, ends_at:, at: starts_at - 2.days, **attribs)
    Timecop.freeze(at) do
      create(:event, calendar: calendar, creator: creator, name: "Visit from Mom", starts_at: starts_at,
        ends_at: ends_at, **attribs)
    end
  end

  def run_at(time)
    Timecop.freeze(time) { perform_job }
  end

  def charges
    Billing::Transaction.where(type_id: type.id).order(:incurred_on).to_a
  end

  context "with a booking that doesn't repeat" do
    let!(:event) do
      set_rate(15, at: t0 - 10.days)
      book(starts_at: t0, ends_at: t0 + 2.days - 4.hours) # Two nights.
    end

    it "charges the creator's household once the booking ends, and only once" do
      run_at(t0 + 1.day)
      expect(charges).to be_empty

      run_at(t0 + 2.days)
      expect(charges.size).to eq(1)
      txn = charges.first
      expect(txn.account.household).to eq(creator.household)
      expect([txn.quantity, txn.unit_price, txn.value]).to eq([2, 15, 30])
      expect(txn.incurred_on).to eq(t0.to_date)
      expect(txn.description).to eq("Guest Room: Visit from Mom (Jan 08 2027)")
      expect(txn.statementable).to eq(event)

      run_at(t0 + 2.days + 1.hour)
      expect(charges.size).to eq(1)
    end

    it "charges the rate it was booked at, even after the rate changes or charging stops" do
      set_rate(20, at: t0 - 1.day)
      set_rate(nil, at: t0 - 12.hours)
      run_at(t0 + 3.days)
      expect(charges.map(&:unit_price)).to eq([15])
    end

    it "counts the booking's times as they are when it ends" do
      Timecop.freeze(t0 - 1.day) { event.update!(ends_at: t0 + 3.days) }
      run_at(t0 + 4.days)
      expect(charges.map(&:quantity)).to eq([3])
    end

    it "doesn't charge again after a biller deletes the charge" do
      run_at(t0 + 2.days)
      charges.first.destroy
      run_at(t0 + 3.days)
      expect(charges).to be_empty
    end

    it "doesn't charge for an event whose creator was deleted" do
      Timecop.freeze(t0 - 1.day) { People::UserDeletion.new(user: creator, actor: create(:admin)).perform! }
      run_at(t0 + 3.days)
      expect(Billing::Transaction.where(type_id: type.id)).to be_empty
    end
  end

  it "doesn't charge a booking made before the calendar charged" do
    book(starts_at: t0, ends_at: t0 + 2.hours)
    set_rate(15, at: t0 - 1.day)
    run_at(t0 + 1.day)
    expect(charges).to be_empty
  end

  it "doesn't charge meal events, which are billed by the meal" do
    set_rate(15, at: t0 - 10.days)
    calendar.update!(meal_hostable: true, abbrv: "GR")
    meal = Timecop.freeze(t0 - 2.days) do
      create(:meal, served_at: t0, calendars: [calendar]).tap do |m|
        m.build_events
        m.save!
      end
    end
    eventlet = meal.events.first.eventlets.first
    expect(eventlet.calendar_rate).to be_nil
    # Even if a meal event had a rate somehow, the job skips it.
    eventlet.update_column(:calendar_rate_id, calendar.current_rate.id)
    # (A meal event also has no creator, which the meal_or_creator DB constraint enforces.)
    run_at(t0 + 1.day)
    expect(charges).to be_empty
  end

  it "charges by the hour" do
    set_rate(10, at: t0 - 10.days, charge_per: :hour)
    book(starts_at: t0, ends_at: t0 + 90.minutes)
    run_at(t0 + 1.day)
    expect(charges.map { |c| [c.quantity, c.value] }).to eq([[1.5, 15]])
  end

  context "with a repeating booking" do
    # Weekly, Fridays 3pm to Saturday 11am (one night), from t0.
    let!(:event) do
      book(starts_at: t0, ends_at: t0 + 20.hours, at: t0 - 20.days,
        recurrence_rule: IceCube::Rule.weekly.to_hash)
    end

    before do
      set_rate(15, at: t0 - 10.days)
      set_rate(20, at: t0 + 3.days)
      set_rate(nil, at: t0 + 10.days)
    end

    it "charges each occurrence once, at the rate in effect when it starts" do
      run_at(t0 + 1.day)
      run_at(t0 + 8.days)
      run_at(t0 + 8.days + 1.hour)
      run_at(t0 + 15.days)
      expect(charges.map { |c| [c.incurred_on, c.unit_price] })
        .to eq([[t0.to_date, 15], [(t0 + 7.days).to_date, 20]])
    end

    it "uses an occurrence's own times, and skips deleted occurrences" do
      second = t0 + 7.days
      create(:event_override, event: event, occurrence_start: second, starts_at: second,
        ends_at: second + 2.days)
      create(:event_override, event: event, occurrence_start: t0, deleted: true)
      run_at(t0 + 10.days)
      expect(charges.map { |c| [c.incurred_on, c.quantity] }).to eq([[second.to_date, 2]])
    end
  end
end
