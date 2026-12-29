# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionForm do
  let(:account) { create(:account) }
  let(:permitted) { Billing::TransactionPolicy.new(create(:biller), Billing::Transaction.new).permitted_attributes }

  def form_for(params)
    described_class.new(transaction: Billing::Transaction.new(account: account), params: params,
      permitted: permitted)
  end

  let(:base) { {incurred_on: "2026-12-01", description: "Stuff"} }

  context "with a type that has no unit" do
    it "saves the amount and drops any quantity and unit price" do
      form = form_for(base.merge(type_key: "built_in:othchg", value: "12.50", quantity: "3", unit_price: "2"))
      expect(form.save).to be(true)
      expect(form.transaction.reload).to have_attributes(value: 12.5, quantity: nil, unit_price: nil,
        built_in_type_id: "othchg")
    end

    it "requires a positive amount" do
      form = form_for(base.merge(type_key: "built_in:othchg", value: "0"))
      expect(form).not_to be_valid
      expect(form.errors[:value]).to be_present
    end
  end

  context "with a type that has a unit" do
    let(:type) { create(:transaction_type, community: account.community, unit: "night") }

    it "computes the amount from quantity and unit price" do
      form = form_for(base.merge(type_key: type.select_value, quantity: "2", unit_price: "15", value: ""))
      expect(form.save).to be(true)
      expect(form.transaction.reload).to have_attributes(value: 30, quantity: 2, unit_price: 15,
        custom_type: type)
    end

    it "requires quantity and unit price" do
      form = form_for(base.merge(type_key: type.select_value, value: "10"))
      expect(form).not_to be_valid
      expect(form.errors[:quantity]).to be_present
      expect(form.errors[:unit_price]).to be_present
    end

    it "takes a decimal quantity and a unit price with 4 places, rounding the amount to cents" do
      form = form_for(base.merge(type_key: type.select_value, quantity: "1.5", unit_price: "0.1372"))
      expect(form.save).to be(true)
      expect(form.transaction.reload).to have_attributes(quantity: 1.5, unit_price: BigDecimal("0.1372"),
        value: BigDecimal("0.21"))
    end

    it "rejects more decimal places than the columns keep, instead of rounding them" do
      form = form_for(base.merge(type_key: type.select_value, quantity: "2.555", unit_price: "1.23456"))
      expect(form).not_to be_valid
      expect(form.errors.details[:quantity]).to include(error: :too_many_decimals, count: 2)
      expect(form.errors.details[:unit_price]).to include(error: :too_many_decimals, count: 4)
      expect(form.errors[:unit_price]).to include("can have at most 4 decimal places")
    end

    it "ignores trailing zeros and reads the locale's decimal style" do
      I18n.with_locale(:fr) do
        form = form_for(base.merge(type_key: type.select_value, quantity: "1,500", unit_price: "0,137200"))
        expect(form.save).to be(true)
      end
      expect(Billing::Transaction.last).to have_attributes(quantity: 1.5, unit_price: BigDecimal("0.1372"))
    end

    it "requires a positive quantity" do
      form = form_for(base.merge(type_key: type.select_value, quantity: "0", unit_price: "15"))
      expect(form).not_to be_valid
      expect(form.errors.details[:quantity]).to include(hash_including(error: :greater_than))
    end
  end

  it "rejects built-in types that only Gather adds, such as meal" do
    form = form_for(base.merge(type_key: "built_in:meal", quantity: "2", unit_price: "5"))
    expect(form).not_to be_valid
    expect(form.errors.details[:type_key]).to include(hash_including(error: :inclusion))
  end

  it "rejects inactive, non-manual and other communities' types" do
    inactive = create(:transaction_type, :inactive, community: account.community)
    automatic = create(:transaction_type, community: account.community, manual: false)
    elsewhere = create(:transaction_type, community: create(:community))
    [inactive.select_value, automatic.select_value, elsewhere.select_value, "built_in:late", ""].each do |key|
      form = form_for(base.merge(type_key: key, value: "5"))
      expect(form).not_to be_valid
      expect(form.errors[:type_key]).to be_present, key
    end
  end
end
