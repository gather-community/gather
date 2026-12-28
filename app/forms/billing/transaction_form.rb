# frozen_string_literal: true

module Billing
  # Adds a transaction to an account by hand. A type with a unit takes a quantity and unit price, and the
  # amount is their product. Any other type takes an amount.
  class TransactionForm
    include ActiveModel::Conversion
    include ActiveModel::Validations
    include ActiveModel::Validations::Callbacks
    extend AttributeNormalizer::ClassMethods

    attr_reader :transaction

    delegate :incurred_on, :incurred_on=, :description, :description=, :value, :value=, :quantity, :quantity=,
      :unit_price, :unit_price=, :type, :type_key, :type_key=, :account, :persisted?, :new_record?, :id,
      :to_param, to: :transaction
    # So a field re-shown after an error has what was typed, not the value rounded to the column.
    delegate :quantity_before_type_cast, :quantity_came_from_user?, :unit_price_before_type_cast,
      :unit_price_came_from_user?, to: :transaction

    normalize_attributes :description

    before_validation :apply_pricing

    validates :incurred_on, :description, presence: true
    validates :description, length: {maximum: Transaction::DESCRIPTION_MAX_LENGTH}
    validate :type_allowed
    validate :quantity_valid, :unit_price_valid, if: :priced?
    validate :value_valid, unless: :priced?

    def self.model_name
      Transaction.model_name
    end

    delegate :model_name, to: :class

    class << self
      delegate :human_attribute_name, to: Transaction
    end

    def initialize(transaction:, params: nil, permitted: [])
      @transaction = transaction
      return if params.nil?
      params = ActionController::Parameters.new(params) unless params.is_a?(ActionController::Parameters)
      # Assign through our own writers so the description gets normalized.
      params.permit(permitted).each { |attr, value| send(:"#{attr}=", value) }
    end

    def save
      return false unless valid?
      transaction.save!
    end

    private

    def priced?
      type&.unit?
    end

    # The form submits every field, though it only shows those for the chosen type. Drop the others.
    def apply_pricing
      if priced?
        if quantity.to_d.positive? && unit_price.to_d.positive?
          transaction.value = (quantity * unit_price).round(2)
        end
      else
        transaction.quantity = nil
        transaction.unit_price = nil
      end
    end

    def type_allowed
      if type.nil?
        errors.add(:type_key, :blank)
      elsif !type.manual || !type.active?
        errors.add(:type_key, :inclusion)
      end
    end

    def quantity_valid
      if quantity.blank?
        errors.add(:quantity, :blank)
      elsif !quantity.positive?
        errors.add(:quantity, :greater_than, count: 0)
      else
        validate_decimals(:quantity, Transaction::QUANTITY_DECIMALS)
      end
    end

    def unit_price_valid
      if unit_price.blank?
        errors.add(:unit_price, :blank)
      elsif !unit_price.positive?
        errors.add(:unit_price, :greater_than, count: 0)
      else
        validate_decimals(:unit_price, Transaction::UNIT_PRICE_DECIMALS)
      end
    end

    # The column would round extra decimal places without saying so, so check what was typed. It's read in
    # the locale's style ("0,13725" in French), as the column reads it. Trailing zeros don't count.
    def validate_decimals(attr, max)
      raw = transaction.read_attribute_before_type_cast(attr)
      return unless raw.is_a?(String)
      decimals = Gather::LocalizedNumber.normalize(raw.strip).to_s[/\.(\d+)\z/, 1].to_s.sub(/0+\z/, "")
      errors.add(attr, :too_many_decimals, count: max) if decimals.length > max
    end

    def value_valid
      if value.blank?
        errors.add(:value, :blank)
      elsif !value.positive?
        errors.add(:value, :greater_than, count: 0)
      end
    end
  end
end
