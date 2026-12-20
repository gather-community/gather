# frozen_string_literal: true

module Billing
  # Creates and edits a community's transaction types. Once a type is in use, only `manual` can change; the
  # policy's permitted_attributes leaves the other fields out, and this form refuses them as well.
  class TransactionTypeForm
    include ActiveModel::Conversion
    include ActiveModel::Validations
    include ActiveModel::Validations::Callbacks
    extend AttributeNormalizer::ClassMethods

    attr_reader :transaction_type

    delegate :code, :code=, :label, :label=, :unit, :unit=, :manual, :manual=, :effect,
      :persisted?, :new_record?, :id, :to_param, :in_use?, to: :transaction_type

    normalize_attributes :code, with: %i[strip blank downcase]
    normalize_attributes :label, :unit

    validates :code, :label, :effect, presence: true
    validates :code, length: {maximum: TransactionType::CODE_MAX_LENGTH},
      format: {with: TransactionType::CODE_FORMAT}, allow_blank: true
    validates :label, length: {maximum: TransactionType::LABEL_MAX_LENGTH}
    validates :unit, length: {maximum: TransactionType::UNIT_MAX_LENGTH},
      format: {with: TransactionType::UNIT_FORMAT}, allow_blank: true
    validate :code_not_reserved
    validate :code_unique
    validate :locked_attributes_unchanged

    def self.model_name
      TransactionType.model_name
    end

    delegate :model_name, to: :class

    class << self
      delegate :human_attribute_name, to: TransactionType
    end

    # A new type's unit field starts as "each" in the user's language, since most priced types are counted.
    def initialize(transaction_type:, params: nil, permitted: [])
      @transaction_type = transaction_type
      @transaction_type.unit = I18n.t("billing.units.each") if @transaction_type.new_record? && params.nil?
      return if params.nil?
      params = ActionController::Parameters.new(params) unless params.is_a?(ActionController::Parameters)
      # Assign through our own writers so the attributes get normalized.
      params.permit(permitted).each { |attr, value| send(:"#{attr}=", value) }
    end

    def effect=(value)
      transaction_type.effect = value.presence
    end

    # Locks the row first, so a transaction can't start using the type between the in-use check (here and
    # in the model's before_save) and the commit.
    def save
      saved = false
      TransactionType.transaction do
        if transaction_type.persisted?
          # lock! reloads the row and refuses unsaved changes, so set them aside and put them back on top.
          changes = transaction_type.changes.transform_values(&:last)
          transaction_type.restore_attributes
          transaction_type.lock!
          transaction_type.assign_attributes(changes)
        end
        next unless valid?
        transaction_type.save!
        saved = true
      end
      saved
    end

    private

    def code_not_reserved
      return if code.blank? || BuiltInTransactionType.reserved_codes.exclude?(code)
      errors.add(:code, :reserved)
    end

    def code_unique
      return if code.blank?
      others = TransactionType.in_community(transaction_type.community).where(code: code)
        .where.not(id: transaction_type.id)
      errors.add(:code, :taken) if others.exists?
    end

    def locked_attributes_unchanged
      return unless transaction_type.persisted? && in_use?
      (transaction_type.changed & TransactionType::LOCKED_ATTRIBUTES).each do |attr|
        errors.add(attr, :locked)
      end
    end
  end
end
