# frozen_string_literal: true

# Lets a transaction's quantity be a decimal (1.5 hours, 312.4 kWh) and its unit price have 4 decimal places
# (an electricity rate of $0.1372/kWh). The amount stays at cents. Existing values convert exactly.
class AllowDecimalTransactionQuantities < ActiveRecord::Migration[8.1]
  def up
    change_table(:transactions, bulk: true) do |t|
      t.change(:quantity, :decimal, precision: 10, scale: 2)
      t.change(:unit_price, :decimal, precision: 10, scale: 4)
    end
  end

  # Rounds quantities to whole numbers and unit prices to cents.
  def down
    change_table(:transactions, bulk: true) do |t|
      t.change(:quantity, :integer, using: "ROUND(quantity)::integer")
      t.change(:unit_price, :decimal, precision: 10, scale: 2)
    end
  end
end
