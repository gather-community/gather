# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionDecorator do
  let(:community) { Defaults.community }
  let(:account) { create(:account, community: community) }
  let(:transaction) { described_class.new(Billing::Transaction.new(account: account)) }

  describe "#transaction_type_select_options" do
    let!(:guest_room) { create(:transaction_type, community: community, label: "Guest Room", unit: "night") }
    let!(:dues) { create(:transaction_type, community: community, label: "Dues") }
    let!(:refund) { create(:transaction_type, :credit, community: community, label: "Bike Refund") }

    before do
      create(:transaction_type, community: community, label: "Old Fee", deactivated_at: Time.current)
      create(:transaction_type, community: community, label: "Auto Only", manual: false)
      create(:transaction_type, community: create(:community), label: "Elsewhere")
    end

    it "groups manual, active types into charges and credits, sorted by label, with their units" do
      expect(transaction.transaction_type_select_options(community: community)).to eq([
        ["Charge (increases what the household owes)", [
          ["Dues", dues.select_value, {data: {unit: ""}}],
          ["Guest Room", guest_room.select_value, {data: {unit: "night"}}],
          ["Other Charge", "built_in:othchg", {data: {unit: ""}}],
          ["Payout", "built_in:payout", {data: {unit: ""}}]
        ]],
        ["Credit (decreases what the household owes)", [
          ["Bike Refund", refund.select_value, {data: {unit: ""}}],
          ["Other Credit", "built_in:othcrd", {data: {unit: ""}}],
          ["Payment", "built_in:payment", {data: {unit: ""}}],
          ["Reimbursement", "built_in:reimb", {data: {unit: ""}}]
        ]]
      ])
    end

    it "leaves out types with a unit when asked" do
      labels = transaction.transaction_type_select_options(community: community, allow_unit: false)
        .flat_map { |_, options| options.map(&:first) }
      expect(labels).not_to include("Guest Room")
    end

    it "keeps the record's current type even if it's inactive" do
      old_fee = Billing::TransactionType.find_by(label: "Old Fee")
      transaction.object.type = old_fee
      labels = transaction.transaction_type_select_options(community: community).dig(0, 1).map(&:first)
      expect(labels).to include("Old Fee")
    end
  end
end
