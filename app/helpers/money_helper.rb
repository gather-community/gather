# frozen_string_literal: true

# Included in every view (Rails includes all helpers) and in mailer views via ApplicationMailer.
module MoneyHelper
  # Formats an amount of money in the community's currency, with the current locale's separators and symbol
  # position: a CAD amount is "$1,234.50" in English and "1 234,50 $" in French. Use this rather than
  # number_to_currency, which takes the currency from the locale and would show euros in French.
  # Pass `currency:` for amounts that aren't the community's, e.g. a Stripe price. Pages with no current
  # community (the apex domain) must pass it.
  def format_money(amount, currency: nil)
    return if amount.nil?
    currency ||= current_community&.currency
    raise ArgumentError, "format_money needs a current_community or an explicit currency" if currency.nil?
    ERB::Util.html_escape(Money.from_amount(amount, currency).format(sign_before_symbol: true))
  end

  # Formats a unit price, which can have more decimal places than the currency (an electricity rate of
  # $0.1372), without rounding them away: "$0.1372" in English, "0,1372 $" in French. A price with no more
  # places than the currency's shows as format_money shows it.
  def format_unit_price(amount, currency: nil)
    return if amount.nil?
    currency = Money::Currency.wrap(currency || current_community&.currency)
    places = Billing::Transaction.unit_price_decimals(amount)
    if currency.nil? || currency.decimal_places.zero? || places <= currency.decimal_places
      return format_money(amount, currency: currency)
    end
    extra = format("%.#{places}f", amount.abs.to_d.frac)[(2 + currency.decimal_places)..]
    base = format_money(amount.to_d.truncate(currency.decimal_places), currency: currency).to_str
    # The extra digits go right after the last digit, wherever the locale puts the symbol. `base` was escaped
    # by format_money and `extra` is only digits, so the result is safe.
    base.sub(/(\d)(\D*)\z/) { "#{Regexp.last_match(1)}#{extra}#{Regexp.last_match(2)}" }.html_safe # rubocop:disable Rails/OutputSafety
  end

  # A unit price as a form field shows it: in the locale's style with at least two decimal places ("0,1372"
  # in French), or what the person typed if the form is being shown again after an error.
  def unit_price_field_value(amount)
    return amount if amount.nil? || amount.is_a?(String)
    number_with_precision(amount, precision: Billing::Transaction.unit_price_decimals(amount), delimiter: "")
  end
end
