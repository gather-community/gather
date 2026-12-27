# frozen_string_literal: true

# The area code the admin wants for the community's texting number, bought once the campaign is
# approved. No registration has reached production yet, so a non-null column needs no backfill.
class AddAreaCodeToMessagingRegistrations < ActiveRecord::Migration[8.1]
  # The temporary default lets dev databases that already have registrations add the column. Two
  # statements on purpose: the default is dropped once existing rows have it.
  # rubocop:disable Rails/BulkChangeTable
  def change
    add_column :messaging_registrations, :area_code, :string, limit: 3, null: false, default: ""
    change_column_default :messaging_registrations, :area_code, from: "", to: nil
  end
  # rubocop:enable Rails/BulkChangeTable
end
