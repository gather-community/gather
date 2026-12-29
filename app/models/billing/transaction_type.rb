# frozen_string_literal: true

module Billing
  # A transaction type a community defines for itself, alongside the built-in ones
  # (Billing::BuiltInTransactionType, which has the same interface).
  #
  # Once any transaction, template or calendar rate uses a type, its code, label, effect and unit are fixed:
  # transactions already on statements were described with them, and a calendar charges with it. A type in use
  # can't be deleted either, but it can be deactivated, which keeps it off the forms for new transactions,
  # templates and calendar rates.
  class TransactionType < ApplicationRecord
    include Deactivatable

    CODE_MAX_LENGTH = 12
    LABEL_MAX_LENGTH = 24
    UNIT_MAX_LENGTH = 8
    CODE_FORMAT = /\A[a-z0-9]+\z/
    # Letters in any language, e.g. nuit or Stück.
    UNIT_FORMAT = /\A\p{L}+\z/
    EFFECTS = %i[increase decrease].freeze
    LOCKED_ATTRIBUTES = %w[code label effect unit].freeze

    # Raised when a locked attribute of a type in use is changed (see the class comment).
    class LockedError < StandardError; end

    acts_as_tenant :cluster

    belongs_to :community, inverse_of: :transaction_types
    # Deleting a type in use is blocked by the FKs' ON DELETE RESTRICT, so it raises
    # ActiveRecord::InvalidForeignKey however it's attempted. (Not dependent: :restrict_with_exception, which
    # checks the association in memory and can go stale.)
    has_many :transactions, class_name: "Billing::Transaction", foreign_key: :type_id,
      inverse_of: :custom_type
    has_many :templates, class_name: "Billing::Template", foreign_key: :type_id, inverse_of: :custom_type
    has_many :calendar_rates, class_name: "Calendars::Rate", foreign_key: :type_id, inverse_of: :type

    scope :in_community, ->(c) { where(community: c) }
    scope :by_label, -> { alpha_order(:label) }
    scope :manual, -> { where(manual: true) }
    scope :without_unit, -> { where(unit: nil) }

    before_save :assert_locked_attributes_unchanged

    # The built-in or custom type a select box value names (see #select_value), or nil. A custom type must
    # belong to the given community.
    def self.find_by_select_value(value, community_id:)
      kind, key = value.to_s.split(":", 2)
      case kind
      when "built_in" then BuiltInTransactionType[key]
      when "custom" then where(community_id: community_id).find_by(id: key)
      end
    end

    def effect
      self[:effect]&.to_sym
    end

    def increaser?
      effect == :increase
    end

    def display_code
      code
    end

    def unit?
      unit.present?
    end

    def built_in?
      false
    end

    def in_use?
      return false if new_record?
      transactions.exists? || templates.exists? || calendar_rates.exists?
    end

    def select_value
      "custom:#{id}"
    end

    private

    # The form doesn't offer these fields once the type is in use. This catches a transaction added while
    # the form was open, and any other writer. Callers should hold a lock on the row (see
    # TransactionTypeForm#save), so a transaction can't be added between this check and the commit.
    def assert_locked_attributes_unchanged
      return if new_record?
      changed_locked = changed & LOCKED_ATTRIBUTES
      return if changed_locked.empty? || !in_use?
      raise LockedError,
        "Can't change #{changed_locked.join(", ")} of transaction type #{id}, which is in use"
    end
  end
end
