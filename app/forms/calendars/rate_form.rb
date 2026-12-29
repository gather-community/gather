# frozen_string_literal: true

module Calendars
  # The charge fields on the calendar form. Saving adds a row to the calendar's rate history when they differ
  # from its current rate: a charging row, or one with no type if charging was turned off.
  #
  # The fields come in under calendars_calendar[rate], and the controller saves this in the same DB
  # transaction as the calendar.
  class RateForm
    include ActiveModel::Conversion
    include ActiveModel::Validations

    attr_reader :calendar, :type_id, :charge_per, :rate, :saved_rate

    validate :type_allowed
    validates :charge_per, inclusion: {in: Rate::CHARGE_PERS.map(&:to_s)}, if: :charging?
    validate :rate_valid, if: :charging?

    def self.model_name
      Rate.model_name
    end

    delegate :model_name, to: :class

    class << self
      delegate :human_attribute_name, to: Rate
    end

    def initialize(calendar:, params: nil)
      @calendar = calendar
      current = calendar.charging_rate
      @params_given = !params.nil?
      if params.nil?
        @type_id = current&.type_id&.to_s
        @charge_per = current&.charge_per&.to_s
        @rate = current&.rate
      else
        @type_id = params[:type_id].presence
        @charge_per = params[:charge_per].presence
        @rate = params[:rate].presence&.strip
      end
    end

    def persisted?
      false
    end

    def charging?
      type_id.present?
    end

    # Active custom charge types with a unit, plus the current rate's type even if it's since been
    # deactivated, so saving the form doesn't change it.
    def type_options
      Billing::TransactionType.in_community(calendar.community)
        .active_or_selected(calendar.charging_rate&.type_id)
        .where(effect: "increase").where.not(unit: nil).by_label
    end

    # Adds a rate history row if anything changed. Call inside the calendar save's transaction, after the
    # calendar is saved, so a new calendar has an id.
    def save!(created_by:)
      return unless @params_given
      current = calendar.current_rate
      if charging?
        return if current&.same_as?(type_id: type_id, charge_per: charge_per, rate: rate_decimal)
        @saved_rate = calendar.rates.create!(type_id: type_id, charge_per: charge_per, rate: rate_decimal,
          created_by: created_by)
      elsif current&.charging?
        @saved_rate = calendar.rates.create!(created_by: created_by)
      end
    end

    private

    def rate_decimal
      return nil if rate.blank?
      BigDecimal(Gather::LocalizedNumber.normalize(rate.to_s).to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def type_allowed
      return unless charging?
      errors.add(:type_id, :inclusion) unless type_options.exists?(id: type_id)
    end

    def rate_valid
      if rate.blank?
        errors.add(:rate, :blank)
      elsif rate_decimal.nil?
        errors.add(:rate, :not_a_number)
      elsif !rate_decimal.positive?
        errors.add(:rate, :greater_than, count: 0)
      elsif rate_decimal.frac.to_s("F").delete_prefix("0.").sub(/0+\z/, "").length >
          Billing::Transaction::UNIT_PRICE_DECIMALS
        errors.add(:rate, :too_many_decimals, count: Billing::Transaction::UNIT_PRICE_DECIMALS)
      end
    end
  end
end
