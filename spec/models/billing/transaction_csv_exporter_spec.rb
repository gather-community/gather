# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionCsvExporter do
  let(:actor) { create(:biller) }
  let(:policy) do
    Billing::TransactionPolicy.new(actor, Billing::Transaction.new)
  end
  let(:exporter) { described_class.new(Billing::Transaction.oldest_first, policy: policy) }

  describe "to_csv" do
    context "with no transactions" do
      it "returns valid csv" do
        # Full headers are tested below.
        expect(exporter.to_csv).to match(/\A"ID",/)
      end
    end

    context "with transactions" do
      let(:household) { create(:household, name: "Smith") }
      let(:account) { household.accounts[0] }
      let(:meal) { create(:meal, served_at: "2018-08-17 18:15") }
      let(:guest_room) { create(:transaction_type, code: "guestroom", label: "Guest Room", unit: "night") }
      let!(:transactions) do
        Timecop.freeze("2018-09-10 12:00") do
          [
            create(:transaction, account: account, incurred_on: "2018-09-05", value: 1.23,
              built_in_type_id: "othcrd", description: "Mistake correction"),
            create(:transaction, account: account, incurred_on: "2018-09-01", built_in_type_id: "meal",
              quantity: 3, unit_price: 1.50, statementable: meal, description: "Tasty burgers - Adult"),
            create(:transaction, account: account, incurred_on: "2018-09-07", custom_type: guest_room,
              built_in_type_id: nil, quantity: 2.5, unit_price: 15.125, description: "Two nights")
          ]
        end
      end
      let!(:statement) do
        Billing::Statement.new(account: account, prev_balance: 0).tap(&:populate!)
      end

      it "returns valid csv" do
        expect(exporter.to_csv).to eq(prepare_fixture("billing/transactions.csv",
                                                      id: transactions.map(&:id),
                                                      account_id: [account.id],
                                                      statement_id: [statement.id],
                                                      meal_id: [meal.id],
                                                      household_id: [household.id]))
      end

      it "translates built-in codes and types but not custom codes" do
        csv = I18n.with_locale(:fr) { exporter.to_csv }
        rows = CSV.parse(csv, headers: true)
        expect(rows.map { |r| [r["Code"], r["Nom du type"], r["Type"]] }).to eq([
          ["repas", "Repas", "frais"],
          ["autrecredit", "Autre crédit", "crédit"],
          ["guestroom", "Guest Room", "frais"]
        ])
      end
    end
  end
end
