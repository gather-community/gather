# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261220100100_move_dues_to_custom_transaction_type")

describe MoveDuesToCustomTransactionType do
  let!(:english) { Defaults.community }
  let!(:french) { create(:community).tap { |c| c.settings.locale = "fr" and c.save! } }
  let(:english_account) { create(:account, community: english) }
  let(:french_account) { create(:account, community: french) }

  # Built-in dues no longer exists in the app, so dues rows have to be written around its checks.
  let!(:english_dues) { dues_transaction(english_account) }
  let!(:french_dues) { dues_transaction(french_account) }
  let!(:dues_template) do
    create(:billing_template, community: french).tap { |t| t.update_columns(built_in_type_id: "dues") }
  end
  let!(:other) { create(:transaction, account: english_account, built_in_type_id: "othchg") }

  it "gives each community a dues type in its language and moves its dues onto it, and back on down" do
    migrate(:up)

    english_type = Billing::TransactionType.find_by!(community: english)
    french_type = Billing::TransactionType.find_by!(community: french)
    expect(english_type).to have_attributes(code: "dues", label: "Membership Dues", effect: :increase,
      manual: true, unit: nil)
    expect(french_type).to have_attributes(code: "cotisation", label: "Cotisation")
    expect(english_dues.reload).to have_attributes(custom_type: english_type, built_in_type_id: nil)
    expect(french_dues.reload).to have_attributes(custom_type: french_type, built_in_type_id: nil)
    expect(dues_template.reload).to have_attributes(custom_type: french_type, built_in_type_id: nil)
    expect(other.reload).to have_attributes(custom_type: nil, built_in_type_id: "othchg")

    migrate(:down)

    expect(Billing::TransactionType.count).to eq(0)
    expect(english_dues.reload).to have_attributes(type_id: nil, built_in_type_id: "dues")
    expect(dues_template.reload).to have_attributes(type_id: nil, built_in_type_id: "dues")
  end

  def dues_transaction(account)
    create(:transaction, account: account).tap { |t| t.update_columns(built_in_type_id: "dues") }
  end

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
  end
end
