# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionTypeForm do
  let(:community) { Defaults.community }
  let(:permitted) { %i[code label effect unit manual] }

  def form_for(type, params)
    described_class.new(transaction_type: type, params: params, permitted: permitted)
  end

  it "starts a new type's unit as 'each' in the user's language" do
    form = described_class.new(transaction_type: Billing::TransactionType.new(community: community))
    expect(form.unit).to eq("each")
  end

  it "creates a type, downcasing the code and blanking an empty unit" do
    form = form_for(Billing::TransactionType.new(community: community),
      code: " GuestRoom ", label: "Guest Room", effect: "increase", unit: "", manual: "1")
    expect(form.save).to be(true)
    expect(form.transaction_type.reload).to have_attributes(code: "guestroom", label: "Guest Room",
      effect: :increase, unit: nil, manual: true)
  end

  it "rejects a bad code format, a code that's too long, and a long label" do
    form = form_for(Billing::TransactionType.new(community: community),
      code: "guest room!", label: "x" * 25, effect: "increase")
    expect(form.save).to be(false)
    expect(form.errors[:code]).to be_present
    expect(form.errors[:label]).to be_present
  end

  it "allows codes of up to 12 lowercase letters and numbers, without dashes" do
    {"guest-room" => false, "a" * 13 => false, "guestroom123" => true}.each do |code, valid|
      form = form_for(Billing::TransactionType.new(community: community), code: code, label: "X",
        effect: "increase")
      expect(form.valid?).to be(valid), "expected '#{code}' to be #{valid ? "valid" : "invalid"}"
    end
  end

  it "allows units of up to 8 letters in any language" do
    {"kWh" => true, "Stück" => true, "nuitées" => true, "m3" => false, "per night" => false,
     "a" * 9 => false}.each do |unit, valid|
      form = form_for(Billing::TransactionType.new(community: community), code: "x", label: "X",
        effect: "increase", unit: unit)
      expect(form.valid?).to be(valid), "expected '#{unit}' to be #{valid ? "valid" : "invalid"}"
    end
  end

  it "rejects built-in codes in any language" do
    %w[meal repas autrecredit].each do |code|
      form = form_for(Billing::TransactionType.new(community: community), code: code, label: "X",
        effect: "increase")
      expect(form).not_to be_valid
      expect(form.errors.details[:code]).to include(error: :reserved), code
    end
  end

  it "rejects a code another type in the community has" do
    create(:transaction_type, community: community, code: "dues")
    form = form_for(Billing::TransactionType.new(community: community), code: "dues", label: "X",
      effect: "increase")
    expect(form).not_to be_valid
    expect(form.errors.details[:code]).to include(error: :taken)
  end

  it "requires an effect" do
    form = form_for(Billing::TransactionType.new(community: community), code: "x", label: "X", effect: "")
    expect(form).not_to be_valid
    expect(form.errors[:effect]).to be_present
  end

  context "with a type in use" do
    let(:type) { create(:transaction_type, community: community, label: "Guest Room") }

    before { create(:transaction, built_in_type_id: nil, custom_type: type) }

    it "refuses locked fields with an error rather than raising" do
      form = form_for(type, label: "Spare Room", manual: "0")
      expect(form.save).to be(false)
      expect(form.errors.details[:label]).to include(error: :locked)
      expect(type.reload.label).to eq("Guest Room")
    end

    it "saves a change to manual" do
      form = form_for(type, manual: "0")
      expect(form.save).to be(true)
      expect(type.reload.manual).to be(false)
    end
  end

  it "keeps edits made before locking the row" do
    type = create(:transaction_type, community: community, label: "Guest Room")
    form = form_for(type, label: "Spare Room")
    expect(form.save).to be(true)
    expect(type.reload.label).to eq("Spare Room")
  end
end
