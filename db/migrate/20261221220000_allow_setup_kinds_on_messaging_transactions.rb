# frozen_string_literal: true

# The texting setup payment, and the registration fees Telnyx charges, are ledger entries of their own.
class AllowSetupKindsOnMessagingTransactions < ActiveRecord::Migration[8.1]
  OLD_KINDS = "kind IN ('topup_credit', 'topup_reversal', 'manual')"
  NEW_KINDS = "kind IN ('topup_credit', 'topup_reversal', 'setup_credit', 'setup_reversal', " \
    "'brand_fee', 'review_fee', 'campaign_prepaid', 'manual')"

  def up
    remove_check_constraint :messaging_transactions, OLD_KINDS, name: "kind_valid"
    add_check_constraint :messaging_transactions, NEW_KINDS, name: "kind_valid"
  end

  def down
    remove_check_constraint :messaging_transactions, NEW_KINDS, name: "kind_valid"
    add_check_constraint :messaging_transactions, OLD_KINDS, name: "kind_valid"
  end
end
