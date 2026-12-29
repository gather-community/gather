# frozen_string_literal: true

module Billing
  # Things common to transactions and templates.
  #
  # Each names its type in exactly one of two columns (a DB check constraint enforces this):
  # built_in_type_id, the code of a Billing::BuiltInTransactionType, or type_id, a community's
  # Billing::TransactionType. Use `type` and `type=`, which handle both.
  module Transactable
    extend ActiveSupport::Concern

    # Raised when a record names a type that doesn't exist or belongs to another community.
    class InvalidTypeError < StandardError; end

    included do
      belongs_to :custom_type, class_name: "Billing::TransactionType", foreign_key: :type_id,
        inverse_of: model_name.element.pluralize.to_sym # :transactions or :templates

      scope :credit, -> { where("amount < 0") }
      scope :charge, -> { where("amount > 0") }

      validate :type_present
      validates :description, presence: true
      validates :value, presence: true, numericality: {greater_than: 0}

      # Before validation too, since an unknown type would otherwise just fail the type_present validation
      # quietly. These are invariants no correct caller breaks, so they raise.
      before_validation :assert_valid_type
      before_save :assert_valid_type
    end

    def type
      custom_type || BuiltInTransactionType[built_in_type_id]
    end

    def type=(type)
      if type.nil?
        self.built_in_type_id = nil
        self.custom_type = nil
      elsif type.built_in?
        self.built_in_type_id = type.code
        self.custom_type = nil
      else
        self.built_in_type_id = nil
        self.custom_type = type
      end
    end

    # The type as a form field value (see BuiltInTransactionType#select_value).
    def type_key
      type&.select_value
    end

    def type_key=(value)
      self.type = TransactionType.find_by_select_value(value, community_id: transactable_community_id)
    end

    delegate :code, :effect, :increaser?, to: :type, allow_nil: true

    # Amount is a signed value reflecting the effect on the balance of the associated account.
    # We don't store the sign in the database because it's confusing to users to have to enter a
    # negative value for a payment. Also, in a double entry accounting system it's not quite that simple.
    # Here, we are imposing the idea that all transactions have positive values and we determine
    # the effect on the account by consulting the transaction type.
    def amount
      increaser? ? value : -value
    end

    private

    def transactable_community_id
      raise NotImplementedError
    end

    def type_present
      errors.add(:type_key, :blank) if type.nil?
    end

    def assert_valid_type
      if built_in_type_id.present? && BuiltInTransactionType[built_in_type_id].nil?
        raise InvalidTypeError, "Unknown built-in transaction type '#{built_in_type_id}'"
      end
      return if custom_type.nil? || custom_type.community_id == transactable_community_id
      raise InvalidTypeError, "Transaction type #{custom_type.id} belongs to another community"
    end
  end
end
