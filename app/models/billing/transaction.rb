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
#  quantity           :decimal(10, 2)
#  statement_id       :integer
#  statementable_id   :integer
#  statementable_type :string(32)
#  type_id            :bigint
#  unit_price         :decimal(10, 4)
#  updated_at         :datetime         not null
#  value              :decimal(10, 2)   not null
#
module Billing
  # Models a transaction in a billing account.
  class Transaction < ApplicationRecord
    include Transactable
    include TransactionSearchConfig

    DESCRIPTION_MAX_LENGTH = 255
    # Decimal places, matching the columns' scale. The amount is always rounded to cents.
    QUANTITY_DECIMALS = 2
    UNIT_PRICE_DECIMALS = 4

    # How many decimal places a unit price needs to show it exactly: at least 2, at most the column's scale.
    def self.unit_price_decimals(amount)
      return 2 if amount.nil?
      digits = amount.to_d.abs.frac.to_s("F").delete_prefix("0.").sub(/0+\z/, "")
      digits.length.clamp(2, UNIT_PRICE_DECIMALS)
    end

    acts_as_tenant :cluster

    self.table_name = "transactions"

    belongs_to :account
    belongs_to :statement
    belongs_to :statementable, polymorphic: true
    # The calendar booking this charges for, if any. The DB nullifies its transaction_id on delete.
    has_one :calendar_eventlet_charge, class_name: "Calendars::EventletCharge",
      inverse_of: :charge_transaction

    scope :in_community, ->(c) { joins(:account).merge(Billing::Account.in_community(c)) }
    scope :for_household, ->(h) { joins(account: :household).where("households.id = ?", h.id) }
    scope :for_community_or_household,
      ->(c, h) { joins(:account).merge(Billing::Account.for_community_or_household(c, h)) }
    scope :incurred_between, ->(a, b) { where("incurred_on >= ? AND incurred_on <= ?", a, b) }
    # Takes the first and last days of the range, as Dates or "YYYYMMDD" strings, and includes
    # everything recorded on the last day. Comparing created_at to the bare date would stop at the
    # midnight that starts it. Days are in the current time zone, the community's in a request.
    scope :recorded_between, lambda { |a, b|
      where(created_at: a.to_date.in_time_zone.beginning_of_day..b.to_date.in_time_zone.end_of_day)
    }
    scope :no_statement, -> { where(statement_id: nil) }
    scope :newest_first, -> { order(incurred_on: :desc, created_at: :desc) }
    scope :oldest_first, -> { order(:incurred_on, :created_at) }

    delegate :household, :household_id, :community_id, :community, to: :account

    before_validation do
      # Respect qty and unit price
      self.value = (quantity * unit_price).round(2) if quantity.present? && unit_price.present?
    end

    after_create do
      account.transaction_added!(self)
    end

    after_destroy do
      account.recalculate! if statement_id.nil?
    end

    validates :incurred_on, presence: true
    validate :quantity_and_unit_price

    def self.date_range(account: nil, community: nil)
      txns = all
      txns = txns.where(account: account) unless account.nil?
      txns = txns.in_community(community) unless community.nil?
      return nil if txns.none?
      [
        [txns.minimum(:created_at).to_date, txns.minimum(:incurred_on)].min,
        [txns.maximum(:created_at).to_date, txns.maximum(:incurred_on)].max
      ]
    end

    # Used only for CSV
    def chg_crd
      I18n.t("billing.charge_credit.#{increaser? ? "charge" : "credit"}")
    end

    def meal_id
      (statementable_type == "Meals::Meal") ? statementable_id : nil
    end

    def statement?
      !statement_id.nil?
    end

    private

    def transactable_community_id
      account&.community_id
    end

    def quantity_and_unit_price
      if quantity.present? && unit_price.blank?
        errors.add(:unit_price, :blank_with_quantity)
      elsif quantity.blank? && unit_price.present?
        errors.add(:quantity, :blank_with_unit_price)
      end
    end
  end
end
