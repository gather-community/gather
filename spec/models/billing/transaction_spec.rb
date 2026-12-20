# frozen_string_literal: true

require "rails_helper"

describe Billing::Transaction do
  describe "#type" do
    let(:account) { create(:account) }

    it "resolves a built-in type" do
      transaction = build(:transaction, account: account, built_in_type_id: "meal")
      expect(transaction.type).to eq(Billing::BuiltInTransactionType["meal"])
      expect(transaction.code).to eq("meal")
    end

    it "resolves a custom type, and type= switches between kinds" do
      custom = create(:transaction_type, community: account.community)
      transaction = build(:transaction, account: account)
      transaction.type = custom
      expect(transaction).to have_attributes(type: custom, built_in_type_id: nil, code: custom.code)
      transaction.type = Billing::BuiltInTransactionType["othcrd"]
      expect(transaction).to have_attributes(custom_type: nil, built_in_type_id: "othcrd")
    end

    it "round-trips through type_key" do
      custom = create(:transaction_type, community: account.community)
      transaction = build(:transaction, account: account)
      transaction.type_key = custom.select_value
      expect(transaction.type).to eq(custom)
      transaction.type_key = "built_in:payment"
      expect(transaction.type_key).to eq("built_in:payment")
    end

    it "raises when saved with an unknown built-in type" do
      transaction = build(:transaction, account: account, built_in_type_id: "dues")
      expect { transaction.save }.to raise_error(Billing::Transactable::InvalidTypeError)
    end

    it "raises when saved with another community's type" do
      other = create(:transaction_type, community: create(:community))
      transaction = build(:transaction, account: account, built_in_type_id: nil, custom_type: other)
      expect { transaction.save }.to raise_error(Billing::Transactable::InvalidTypeError)
    end

    it "can't have both kinds of type or neither, per the DB" do
      transaction = create(:transaction, account: account)
      custom = create(:transaction_type, community: account.community)
      expect { transaction.update_columns(type_id: custom.id) }.to raise_error(ActiveRecord::StatementInvalid)
      expect { transaction.update_columns(built_in_type_id: nil) }.to raise_error(ActiveRecord::StatementInvalid)
    end
  end

  describe "custom credit type" do
    let(:account) { create(:account) }
    let(:transaction) do
      build(:transaction, account: account, built_in_type_id: nil, value: 25,
        custom_type: create(:transaction_type, :credit, community: account.community))
    end

    it "decreases what the household owes" do
      expect(transaction).not_to be_increaser
      expect(transaction.amount).to eq(-25)
      expect(transaction.chg_crd).to eq("credit")
    end
  end

  describe "payout" do
    let(:transaction) { build(:transaction, built_in_type_id: "payout", value: 25) }

    it "increases what the household owes" do
      expect(transaction).to be_increaser
      expect(transaction.amount).to eq(25)
      expect(transaction.chg_crd).to eq("charge")
    end
  end
end
