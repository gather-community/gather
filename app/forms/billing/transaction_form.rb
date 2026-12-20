# frozen_string_literal: true

module Billing
  # Adds a transaction to an account by hand. A type that's priced per unit (Meal, or a custom type with a
  # unit) takes a quantity and unit price, and the amount is their product. Any other type takes an amount.
  class TransactionForm
    include ActiveModel::Conversion
    include ActiveModel::Validations
    include ActiveModel::Validations::Callbacks
    extend AttributeNormalizer::ClassMethods

    attr_reader :transaction

    delegate :incurred_on, :incurred_on=, :description, :description=, :value, :value=, :quantity, :quantity=,
      :unit_price, :unit_price=, :type, :type_key, :type_key=, :account, :persisted?, :new_record?, :id,
      :to_param, to: :transaction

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
        transaction.value = quantity * unit_price if quantity.to_i.positive? && unit_price.to_d.positive?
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

    # The quantity column is an integer, so "2.5" would quietly become 2. Check what was typed instead.
    def quantity_valid
      raw = transaction.quantity_before_type_cast.to_s.strip
      if raw.blank?
        errors.add(:quantity, :blank)
      elsif !raw.match?(/\A\d+\z/)
        errors.add(:quantity, :not_an_integer)
      elsif raw.to_i.zero?
        errors.add(:quantity, :greater_than, count: 0)
      end
    end

    def unit_price_valid
      if unit_price.blank?
        errors.add(:unit_price, :blank)
      elsif !unit_price.positive?
        errors.add(:unit_price, :greater_than, count: 0)
      end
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
