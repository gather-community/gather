# frozen_string_literal: true

# == Schema Information
#
# Table name: transactions
#
#  id                 :integer          not null, primary key
#  account_id         :integer          not null
#  cluster_id         :integer          not null
#  built_in_type_id   :string(16)
#  created_at         :datetime         not null
#  description        :string(255)      not null
#  incurred_on        :date             not null
#  quantity           :integer
#  statement_id       :integer
#  statementable_id   :integer
#  statementable_type :string(32)
#  unit_price         :decimal(10, 2)
#  updated_at         :datetime         not null
#  value              :decimal(10, 2)   not null
#
FactoryBot.define do
  factory :transaction, class: "Billing::Transaction" do
    incurred_on { "2015-10-18" }
    built_in_type_id { "othchg" }
    description { "Some stuff" }
    value { "9.99" }
    account
  end

  factory :meal_transaction, class: "Billing::Transaction" do
    incurred_on { "2015-10-18" }
    built_in_type_id { "meal" }
    description { "Yummy meal" }
    value { "9.99" }
    account
  end
end
