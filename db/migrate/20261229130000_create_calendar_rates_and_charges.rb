# frozen_string_literal: true

# Lets a calendar charge for bookings.
#
# calendar_rates is the calendar's rate history: each row takes effect at its created_at and rows never
# change, so the newest row is the current rate. A row with no type, charge_per or rate records that
# charging was turned off.
#
# A booking (eventlet) that isn't recurring is charged at the rate row it was booked under
# (calendar_eventlets.calendar_rate_id). Each occurrence of a recurring one is charged at the row in effect
# when it starts.
#
# calendar_eventlet_charges records each charge made, so a booking or occurrence is never charged twice.
# occurrence_start is the occurrence's scheduled start for a recurring booking and null otherwise.
class CreateCalendarRatesAndCharges < ActiveRecord::Migration[8.1]
  def change
    create_table(:calendar_rates) do |t|
      t.references(:cluster, null: false, foreign_key: true, index: true)
      t.references(:calendar, null: false, index: false,
        foreign_key: {to_table: :calendar_nodes, on_delete: :cascade})
      t.references(:type, index: true,
        foreign_key: {to_table: :billing_transaction_types, on_delete: :restrict})
      t.string(:charge_per, limit: 8)
      t.decimal(:rate, precision: 10, scale: 4)
      t.references(:created_by, null: false, index: true, foreign_key: {to_table: :users})
      t.datetime(:created_at, null: false)

      t.index(%i[calendar_id created_at])
      t.check_constraint("charge_per IN ('hour', 'night', 'booking')", name: "calendar_rates_charge_per")
      t.check_constraint("num_nonnulls(type_id, charge_per, rate) IN (0, 3)",
        name: "calendar_rates_all_or_none")
      t.check_constraint("rate > 0", name: "calendar_rates_rate_positive")
    end

    add_reference(:calendar_eventlets, :calendar_rate, index: true,
      foreign_key: {to_table: :calendar_rates, on_delete: :nullify})

    create_table(:calendar_eventlet_charges) do |t|
      t.references(:cluster, null: false, foreign_key: true, index: true)
      t.references(:eventlet, null: false, index: false,
        foreign_key: {to_table: :calendar_eventlets, on_delete: :cascade})
      t.datetime(:occurrence_start)
      # Nullified if the transaction is deleted, so the row still stops the occurrence being charged again.
      t.references(:transaction, index: true, foreign_key: {on_delete: :nullify})
      t.datetime(:created_at, null: false)

      t.index(%i[eventlet_id occurrence_start], unique: true, where: "occurrence_start IS NOT NULL",
        name: "index_calendar_eventlet_charges_on_occurrence")
      t.index(:eventlet_id, unique: true, where: "occurrence_start IS NULL",
        name: "index_calendar_eventlet_charges_on_single")
    end
  end
end
