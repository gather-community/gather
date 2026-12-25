# frozen_string_literal: true

module Messaging
  # The costs and package choices shown on the texting setup page.
  class SetupFormDecorator < ApplicationDecorator
    delegate_all

    # Rows for the setup fee breakdown, as [label, amount].
    def setup_fee_rows
      Fees.setup_items.map do |key, cents|
        [h.t("subscription.messaging_transactions.#{key}"), money(cents)]
      end
    end

    def setup_fee
      money(Fees.setup_cents)
    end

    def monthly_fixed
      money(Fees.monthly_fixed_cents)
    end

    # The package radio options, as [label, cents, html_attributes]. Each label says roughly how many texts
    # are left for after the fixed monthly costs. Each radio carries what's due today if it's chosen, and
    # the sentence saying what's charged when, for the messaging--setup controller to show.
    def package_collection
      package_options.map do |option|
        texts = texts_for(option[:cents])
        [h.t("messaging.setups.new.package_option", amount: option[:label], count: texts), option[:cents],
          {data: {total: total_for(option[:cents]), summary: payment_summary_for(option)}}]
      end
    end

    # What's charged today, setup plus the first month of the chosen package, or nil before one is chosen.
    def total_due
      total_for(package_cents) if package_cents.present?
    end

    # What's charged today and every month after, with the amounts once a package is chosen.
    def payment_summary
      option = package_options.find { |o| o[:cents] == package_cents.to_i } if package_cents.present?
      return payment_summary_for(option) if option
      h.t("messaging.setups.new.payment_summary", setup_fee: setup_fee)
    end

    private

    def payment_summary_for(option)
      h.t("messaging.setups.new.payment_summary_package", total: total_for(option[:cents]),
        setup_fee: setup_fee, package: option[:label])
    end

    def total_for(cents)
      money(Fees.setup_cents + cents)
    end

    def money(cents)
      h.format_money(cents.to_d / 100, currency: Fees::CURRENCY)
    end

    # Single-segment texts the rest of a package pays for, rounded down to a multiple of 10 so it reads
    # as the estimate it is.
    def texts_for(cents)
      dollars = (cents - Fees.monthly_fixed_cents).to_d / 100
      ((dollars / price_per_segment).floor / 10) * 10
    end

    def price_per_segment
      @price_per_segment ||= CostCalculator.call(body: "x", country: "US", currency: Fees::CURRENCY)
        .price_per_segment
    end
  end
end
