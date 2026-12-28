# frozen_string_literal: true

module Billing
  # Decorates Transaction for CSV export
  class TransactionCsvDecorator < AccountDecorator
    include CsvDecorable

    def code
      object.type.display_code
    end

    def type_label
      object.type.label
    end

    def unit
      object.type.unit if object.quantity.present?
    end

    def amount
      csv_currency(object.amount)
    end

    def incurred_on
      csv_localize(object.incurred_on)
    end

    def quantity
      h.format_quantity(object.quantity)
    end

    # As many decimal places as the price needs, so a rate of 0.1372 isn't rounded to 0.14.
    def unit_price
      return if object.unit_price.nil?
      h.number_with_precision(object.unit_price, precision: h.unit_price_decimals(object.unit_price))
    end

    def created_at
      csv_localize(object.created_at)
    end
  end
end
