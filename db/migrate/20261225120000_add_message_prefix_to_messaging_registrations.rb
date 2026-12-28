# frozen_string_literal: true

# The prefix that starts every text a community sends ("Twelve Oaks: "), chosen at texting setup.
# No registration has reached production yet, so a non-null column needs no backfill.
class AddMessagePrefixToMessagingRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :messaging_registrations, :message_prefix, :string, limit: 16, null: false
  end
end
