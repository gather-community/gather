# frozen_string_literal: true

module Billing
  # A transaction type built into Gather. Every community has these. Their labels, units and display codes
  # are translated.
  #
  # Has the same interface as Billing::TransactionType (a type a community defines), so callers don't need
  # to know which kind they have. Transactions and templates store a built-in type's `code` in their
  # built_in_type_id column.
  class BuiltInTransactionType
    attr_reader :code, :effect, :manual, :unit_key

    def initialize(code:, effect:, manual:, unit_key: nil)
      @code = code
      @effect = effect
      @manual = manual
      @unit_key = unit_key
      freeze
    end

    TYPES = [
      new(code: "meal", effect: :increase, manual: false, unit_key: :each),
      new(code: "late", effect: :increase, manual: false),
      # Money the community pays out to a household, e.g. to refund a credit balance.
      new(code: "payout", effect: :increase, manual: true),
      new(code: "othchg", effect: :increase, manual: true),
      new(code: "payment", effect: :decrease, manual: true),
      new(code: "reimb", effect: :decrease, manual: true),
      new(code: "initcrd", effect: :decrease, manual: false),
      new(code: "othcrd", effect: :decrease, manual: true)
    ].freeze
    BY_CODE = TYPES.index_by(&:code).freeze
    CODES = BY_CODE.keys.freeze

    def self.all
      TYPES
    end

    def self.[](code)
      BY_CODE[code.to_s]
    end

    def self.increase_codes
      TYPES.select(&:increaser?).map(&:code)
    end

    # Every locale's translated code for every built-in type. Custom type codes can't be any of these, so a
    # code in a CSV always means one type, whatever language it was exported in.
    def self.reserved_codes
      @reserved_codes ||= Gather::Locales::TRANSLATED.flat_map do |locale|
        CODES.map { |code| I18n.t("transaction_type_codes.#{code}", locale: locale) }
      end.concat(CODES).uniq.freeze
    end

    def label
      I18n.t("transaction_codes.#{code}")
    end

    # The code as people see it, e.g. in CSV exports. Translated, unlike `code`, which is a stored key.
    def display_code
      I18n.t("transaction_type_codes.#{code}")
    end

    def unit
      unit_key && I18n.t("billing.units.#{unit_key}")
    end

    def unit?
      !unit_key.nil?
    end

    def increaser?
      effect == :increase
    end

    def built_in?
      true
    end

    def active?
      true
    end

    def in_use?
      true
    end

    # Identifies the type in a select box. Built-in codes and custom type IDs can't collide this way.
    def select_value
      "built_in:#{code}"
    end
  end
end
