# frozen_string_literal: true

module Calendars
  # Tells a member that the rate for their repeating bookings on a calendar changed. Sent by
  # Calendars::RateChangeNoticeJob, one message per creator.
  class RateMailer < ApplicationMailer
    helper :calendar_rates

    def rate_change(rate, events)
      @rate = rate
      @previous = rate.calendar.rates.where("created_at < ? OR (created_at = ? AND id < ?)",
        rate.created_at, rate.created_at, rate.id).newest_first.first
      @previous = nil unless @previous&.charging?
      @calendar = rate.calendar
      @events = events
      @community = @calendar.community
      mail(to: recipient, subject: t(".subject", calendar: @calendar.name))
    end
  end
end
