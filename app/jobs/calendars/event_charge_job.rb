# frozen_string_literal: true

module Calendars
  # Charges for bookings on calendars that have a rate (see Calendars::Rate), once each booking or occurrence
  # has ended. Runs hourly.
  #
  # - The creator's household pays, whoever the booking is for.
  # - A booking that doesn't repeat is charged at the rate it was made under. Each occurrence of a repeating
  #   one is charged at the rate in effect when it starts.
  # - The quantity comes from the booking's own times on that calendar, after any changes to the occurrence.
  # - Calendars::EventletCharge records each charge, so nothing is charged twice. A booking changed after
  #   it's been charged isn't charged again; a biller adjusts it by hand.
  # - Meal events are skipped (meals bill through Meals::Finalizer), as are events whose creator was deleted.
  class EventChargeJob < ApplicationJob
    # How far back to look for bookings that have ended but haven't been charged. Long enough to cover an
    # outage. Bookings are found by when they start, so a repeating booking's occurrence has to start within
    # this, and a single booking has to end within it.
    LOOKBACK = 30.days

    def perform
      Cluster.find_each do |cluster|
        with_cluster(cluster) { charge_cluster }
      end
    end

    private

    def charge_cluster
      calendars = Calendar.non_system.where(id: Rate.where.not(type_id: nil).select(:calendar_id)).to_a
      return if calendars.empty?
      now = Time.current
      finder = EventFinder.new(range: (now - LOOKBACK)..now, calendars: calendars, all_users: true)
      finder.eventlets.each do |eventlet|
        next if eventlet.ends_at > now
        charge(eventlet)
      rescue => e
        data = {eventlet_id: base_eventlet(eventlet).id, occurrence_start: eventlet.occurrence_start}
        Gather::ErrorReporter.instance.report(e, data: data)
      end
    end

    def charge(eventlet)
      base = base_eventlet(eventlet)
      event = base.event
      return if event.meal_id.present?
      return if event.creator.nil? || event.creator.deleted_placeholder?
      rate = rate_for(eventlet, base)
      return if rate.nil?
      return if base.charges.exists?(occurrence_start: eventlet.occurrence_start)

      EventletCharge.transaction do
        txn = create_transaction(eventlet, base, rate)
        base.charges.create!(occurrence_start: eventlet.occurrence_start, charge_transaction: txn)
      end
    rescue ActiveRecord::RecordNotUnique
      # Another run charged it first, and the transaction above was rolled back.
      nil
    end

    def create_transaction(eventlet, base, rate)
      Billing::Transaction.create!(
        account: Billing::AccountManager.instance.account_for(household_id: base.event.creator.household_id,
          community_id: base.calendar.community_id),
        type: rate.type,
        incurred_on: eventlet.starts_at.to_date,
        description: description(eventlet, base),
        quantity: rate.quantity_for(eventlet.starts_at, eventlet.ends_at),
        unit_price: rate.rate,
        statementable: base.event
      )
    end

    # EventFinder gives a transient eventlet for each occurrence of a repeating booking. Its linkable is the
    # stored eventlet it came from.
    def base_eventlet(eventlet)
      eventlet.linkable.is_a?(Eventlet) ? eventlet.linkable : eventlet
    end

    def rate_for(eventlet, base)
      if eventlet.occurrence_start
        base.calendar.charging_rate_at(eventlet.starts_at)
      else
        base.calendar_rate&.then { |r| r.charging? ? r : nil }
      end
    end

    # In the community's language, since the whole household sees it on their statement.
    def description(eventlet, base)
      community = base.calendar.community
      I18n.with_locale(Gather::Locales.for_community(community)) do
        I18n.t("calendars.charges.description", calendar: base.calendar.name, name: base.event.name,
          date: I18n.l(eventlet.starts_at.to_date))
      end.truncate(Billing::Transaction::DESCRIPTION_MAX_LENGTH)
    end
  end
end
