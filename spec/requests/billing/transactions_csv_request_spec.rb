# frozen_string_literal: true

require "rails_helper"

# The transaction CSV export, including custom transaction types. The browser download specs in
# spec/system/billing/accounts_spec.rb cover the export form.
describe "transactions CSV export" do
  let(:actor) { create(:biller) }
  let(:account) { create(:account, community: actor.community) }
  let(:guest_room) {
    create(:transaction_type, community: actor.community, code: "guest-room", label: "Guest Room")
  }

  before do
    create(:transaction, account: account, built_in_type_id: "othchg", incurred_on: "2026-03-01")
    create(:transaction, account: account, built_in_type_id: nil, custom_type: guest_room,
      incurred_on: "2026-03-02")
    use_user_subdomain(actor)
    sign_in(actor)
  end

  it "includes built-in and custom types, with their codes and names" do
    get(account_transactions_path(account, format: :csv),
      params: {col: "incurred", dates: "20260101-20261231"})

    expect(response).to have_http_status(:ok)
    rows = CSV.parse(response.body, headers: true)
    expect(rows.map { |r| [r["Code"], r["Type Name"], r["Type"]] })
      .to eq([%w[othchg Other\ Charge charge], ["guest-room", "Guest Room", "charge"]])
  end
end
