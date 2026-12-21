# frozen_string_literal: true

# Adds community-defined transaction types alongside the built-in ones.
#
# A transaction or template now names its type in exactly one of two columns: built_in_type_id (the key of a
# Billing::BuiltInTransactionType, e.g. "meal") or type_id (a Billing::TransactionType row). The old `code`
# column held the built-in key, so it's copied into built_in_type_id and dropped.
class CreateBillingTransactionTypes < ActiveRecord::Migration[8.1]
  TABLES = %i[transactions billing_templates].freeze

  def up
    create_table(:billing_transaction_types) do |t|
      t.references(:cluster, null: false, foreign_key: true, index: true)
      t.references(:community, null: false, foreign_key: true, index: true)
      t.string(:code, limit: 12, null: false)
      t.string(:label, limit: 24, null: false)
      t.string(:effect, limit: 8, null: false)
      t.boolean(:manual, null: false, default: true)
      t.string(:unit, limit: 8)
      t.datetime(:deactivated_at)
      t.timestamps

      t.index(%i[community_id code], unique: true)
      t.check_constraint("code ~ '^[a-z0-9]+$'", name: "billing_transaction_types_code_format")
      t.check_constraint("effect IN ('increase', 'decrease')", name: "billing_transaction_types_effect")
    end

    TABLES.each do |table|
      add_column(table, :built_in_type_id, :string, limit: 16)
      add_reference(table, :type, index: true,
        foreign_key: {to_table: :billing_transaction_types, on_delete: :restrict})
      execute("UPDATE #{table} SET built_in_type_id = code")
      add_check_constraint(table, "num_nonnulls(built_in_type_id, type_id) = 1",
        name: "#{table}_exactly_one_type")
      remove_column(table, :code)
    end
    # Replaces the index on transactions.code, for lookups like the late fee check.
    add_index(:transactions, :built_in_type_id)
  end

  def down
    TABLES.each do |table|
      add_column(table, :code, :string, limit: 16)
      execute(<<~SQL.squish)
        UPDATE #{table} SET code = COALESCE(built_in_type_id,
          (SELECT code FROM billing_transaction_types tt WHERE tt.id = #{table}.type_id))
      SQL
      change_column_null(table, :code, false)
      execute("ALTER TABLE #{table} DROP CONSTRAINT #{table}_exactly_one_type")
      remove_reference(table, :type, index: true, foreign_key: {to_table: :billing_transaction_types})
      remove_column(table, :built_in_type_id)
    end
    add_index(:transactions, :code)
    drop_table(:billing_transaction_types)
  end
end
