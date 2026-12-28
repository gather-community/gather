# frozen_string_literal: true

# Once carriers approve a community's campaign, Gather buys it a number and links the number to the
# campaign. These columns track that step, and the new number_pending status is the wait for it.
class AddPhoneNumberToMessagingRegistrations < ActiveRecord::Migration[8.1]
  OLD_STATUSES = %w[draft awaiting_payment brand_pending campaign_pending approved failed].freeze
  NEW_STATUSES = %w[draft awaiting_payment brand_pending campaign_pending number_pending approved
    failed].freeze

  # rubocop:disable Rails/BulkChangeTable
  def up
    change_table(:messaging_registrations, bulk: true) do |t|
      t.string :telnyx_messaging_profile_id
      t.datetime :auto_replies_set_at
      t.string :telnyx_number_order_id
      t.string :phone_number, limit: 20
      t.datetime :number_linked_at
      t.datetime :number_ready_at
    end
    # Inbound texts will be routed to a community by the number they were sent to.
    add_index :messaging_registrations, :phone_number, unique: true, where: "phone_number IS NOT NULL"
    replace_status_constraint(NEW_STATUSES)

    # Before this, "approved" meant carriers approved the campaign, and no number was bought. Those
    # registrations still need one. None are in production use yet.
    execute("UPDATE messaging_registrations SET status = 'number_pending' WHERE status = 'approved'")
  end

  def down
    execute("UPDATE messaging_registrations SET status = 'approved' WHERE status = 'number_pending'")
    replace_status_constraint(OLD_STATUSES)
    remove_index :messaging_registrations, :phone_number
    change_table(:messaging_registrations, bulk: true) do |t|
      t.remove :telnyx_messaging_profile_id, :auto_replies_set_at, :telnyx_number_order_id, :phone_number,
        :number_linked_at, :number_ready_at
    end
  end
  # rubocop:enable Rails/BulkChangeTable

  private

  # Through rein, which wants a predicate argument even when removing by name.
  def replace_status_constraint(statuses)
    remove_check_constraint :messaging_registrations, nil, name: "messaging_registrations_status"
    add_check_constraint :messaging_registrations,
      "status IN (#{statuses.map { |s| "'#{s}'" }.join(", ")})", name: "messaging_registrations_status"
  end
end
