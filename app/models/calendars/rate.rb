# frozen_string_literal: true

# == Schema Information
#
# Table name: calendar_rates
#
#  id            :bigint           not null, primary key
#  charge_per    :string(8)
#  cluster_id    :bigint           not null
#  calendar_id   :bigint           not null
#  created_at    :datetime         not null
#  created_by_id :bigint           not null
#  rate          :decimal(10, 4)
#  type_id       :bigint
#
module Calendars
  # One entry in a calendar's rate history. It takes effect at its created_at and never changes, so the
  # calendar's newest row is its current rate. A row with no type, charge_per or rate records that charging
  # was turned off.
  #
  # charge_per decides how a booking is counted. The type's unit is free text (e.g. "night" or "nuit"), so it
  # can't be counted from that.
  class Rate < ApplicationRecord
    CHARGE_PERS = %i[hour night booking].freeze

    acts_as_tenant :cluster

    belongs_to :calendar, class_name: "Calendars::Calendar", inverse_of: :rates
    belongs_to :type, class_name: "Billing::TransactionType", inverse_of: :calendar_rates
    belongs_to :created_by, class_name: "User"
    has_many :eventlets, class_name: "Calendars::Eventlet", foreign_key: :calendar_rate_id,
      inverse_of: :calendar_rate, dependent: :nullify

    scope :newest_first, -> { order(created_at: :desc, id: :desc) }
    scope :in_effect_at, ->(time) { where(created_at: ..time).newest_first }

    before_update { raise "Calendar rates never change, add a new one instead" }

    def charge_per
      self[:charge_per]&.to_sym
    end

    def charging?
      type_id.present?
    end

    # Whether this row charges the same way as the given values.
    def same_as?(type_id:, charge_per:, rate:)
      self.type_id == type_id&.to_i && self.charge_per == charge_per&.to_sym && self.rate == rate&.to_d
    end

    # How many of the rate's units a booking from starts_at to ends_at counts as.
    def quantity_for(starts_at, ends_at)
      case charge_per
      when :hour then ((ends_at - starts_at) / 1.hour).round(Billing::Transaction::QUANTITY_DECIMALS).to_d
      # An all-day booking ends at 23:59:59 on its last day, so this counts the dates crossed. A booking that
      # starts and ends on the same day counts as one night.
      when :night then [(ends_at.to_date - starts_at.to_date).to_i, 1].max.to_d
      when :booking then 1.to_d
      else raise "Can't count a booking for rate #{id || "(new)"}, which doesn't charge"
      end
    end

    def amount_for(starts_at, ends_at)
      (quantity_for(starts_at, ends_at) * rate).round(2)
    end
  end
end
