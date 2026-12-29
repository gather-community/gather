# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionSearchSerializer do
  let(:community) { Defaults.community }
  let(:household) { create(:household, community: community) }
  let(:account) { household.accounts[0] }
  let(:transaction) do
    create(:transaction, account: account, description: "Monthly dues", built_in_type_id: "othchg")
  end

  subject(:data) { described_class.new(transaction).as_json }

  it "serializes without error and includes required fields" do
    expect(data).to include(
      id: transaction.id,
      kind: "transaction",
      community_id: community.id,
      account_id: account.id,
      description: "Monthly dues"
    )
    expect(data).not_to have_key(:code)
  end
end
