# frozen_string_literal: true

module Calendars
  # Tells the creators of repeating bookings on a calendar that its rate changed, started or stopped, since
  # each later occurrence is charged at the rate in effect when it starts. Bookings that don't repeat keep the
  # rate they were made under, so their creators aren't told. Each creator gets one message listing all their
  # affected series.
  class RateChangeNoticeJob < ApplicationJob
    def perform(rate_id)
      with_object_in_cluster_context(klass: Rate, id: rate_id) do |rate|
        affected_series(rate).group_by(&:creator).each do |creator, events|
          next if creator.nil? || creator.deleted_placeholder?
          data = {rate_id: rate.id}
          each_notification_recipient(creator, kind: :calendar_rate_change, data: data) do |user|
            RateMailer.with(recipient: user).rate_change(rate, events).deliver_now
          end
        end
      end
    end

    private

    # Repeating events on the rate's calendar with occurrences after the change. Meal events are billed by
    # the meal, not the calendar.
    def affected_series(rate)
      Event.recurring_through(rate.created_at.to_date)
        .where(id: Eventlet.where(calendar_id: rate.calendar_id).select(:event_id))
        .where(meal_id: nil)
        .includes(:creator)
        .order(:starts_at)
        .to_a
    end
  end
end
