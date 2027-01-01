# frozen_string_literal: true

# Describes calendar rates (Calendars::Rate) in pages and emails.
module CalendarRatesHelper
  # E.g. "$15.00 per night (Guest Room)", using the transaction type's unit and label.
  def rate_description(rate)
    return t("calendars.rates.no_charge") unless rate&.charging?
    t("calendars.rates.description", price: format_unit_price(rate.rate), unit: rate.type.unit,
      type: rate.type.label)
  end
end
