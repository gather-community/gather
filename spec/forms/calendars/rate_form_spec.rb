# frozen_string_literal: true

require "rails_helper"

describe Calendars::RateForm do
  let(:calendar) { create(:calendar) }
  let(:admin) { create(:admin) }
  let(:type) { create(:transaction_type, :with_unit) }

  def save(params)
    form = described_class.new(calendar: calendar, params: params)
    expect(form).to be_valid, form.errors.full_messages.join(", ")
    form.save!(created_by: admin)
    form
  end

  it "adds a rate when charging starts" do
    form = save(type_id: type.id.to_s, charge_per: "night", rate: "15")
    rate = calendar.current_rate
    expect(form.saved_rate).to eq(rate)
    expect([rate.type, rate.charge_per, rate.rate, rate.created_by]).to eq([type, :night, 15, admin])
  end

  it "adds nothing if nothing changed" do
    create(:calendar_rate, calendar: calendar, type: type, charge_per: :night, rate: 15)
    form = save(type_id: type.id.to_s, charge_per: "night", rate: "15.00")
    expect(form.saved_rate).to be_nil
    expect(calendar.rates.count).to eq(1)
  end

  it "adds a rate when the rate changes" do
    create(:calendar_rate, calendar: calendar, type: type, charge_per: :night, rate: 15)
    save(type_id: type.id.to_s, charge_per: "night", rate: "17.5")
    expect(calendar.rates.count).to eq(2)
    expect(calendar.current_rate.rate).to eq(17.5)
  end

  it "adds a row with no type when charging is turned off, and nothing if it was already off" do
    create(:calendar_rate, calendar: calendar, type: type)
    save(type_id: "", charge_per: "night", rate: "15")
    expect(calendar.current_rate).not_to be_charging
    expect(calendar.rates.count).to eq(2)
    save(type_id: "", charge_per: "night", rate: "")
    expect(calendar.rates.count).to eq(2)
  end

  it "adds nothing for a calendar that never charged and still doesn't" do
    save(type_id: "", charge_per: "night", rate: "")
    expect(calendar.rates).to be_empty
  end

  it "changes nothing when no fields were sent" do
    create(:calendar_rate, calendar: calendar, type: type)
    form = described_class.new(calendar: calendar)
    form.save!(created_by: admin)
    expect(calendar.rates.count).to eq(1)
  end

  it "reads the rate in the locale's style" do
    I18n.with_locale(:fr) { save(type_id: type.id.to_s, charge_per: "hour", rate: "0,1375") }
    expect(calendar.current_rate.rate).to eq(BigDecimal("0.1375"))
  end

  describe "validation" do
    def errors(params)
      form = described_class.new(calendar: calendar, params: params)
      form.valid?
      form.errors.details.transform_values { |ds| ds.map { |d| d[:error] } }
    end

    it "needs a rate" do
      expect(errors(type_id: type.id.to_s, charge_per: "night", rate: "")).to eq(rate: [:blank])
    end

    it "needs a positive number with at most four decimal places" do
      expect(errors(type_id: type.id.to_s, charge_per: "night", rate: "abc")).to eq(rate: [:not_a_number])
      expect(errors(type_id: type.id.to_s, charge_per: "night", rate: "-1")).to eq(rate: [:greater_than])
      expect(errors(type_id: type.id.to_s, charge_per: "night", rate: "0.12345"))
        .to eq(rate: [:too_many_decimals])
    end

    it "needs a known charge per" do
      expect(errors(type_id: type.id.to_s, charge_per: "week", rate: "1")).to eq(charge_per: [:inclusion])
    end

    it "only allows active charge types with a unit from the community" do
      credit = create(:transaction_type, :with_unit, :credit)
      no_unit = create(:transaction_type)
      inactive = create(:transaction_type, :with_unit, :inactive)
      other = create(:transaction_type, :with_unit, community: create(:community))
      [credit, no_unit, inactive, other].each do |bad|
        expect(errors(type_id: bad.id.to_s, charge_per: "night", rate: "1")).to eq(type_id: [:inclusion])
      end
    end

    it "allows the current rate's type after it's been deactivated" do
      create(:calendar_rate, calendar: calendar, type: type)
      type.deactivate
      expect(errors(type_id: type.id.to_s, charge_per: "night", rate: "20")).to be_empty
    end

    it "doesn't check the other fields when not charging" do
      expect(errors(type_id: "", charge_per: "", rate: "abc")).to be_empty
    end
  end
end
