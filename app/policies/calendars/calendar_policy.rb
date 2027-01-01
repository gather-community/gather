# frozen_string_literal: true

module Calendars
  class CalendarPolicy < NodePolicy
    alias_method :calendar, :record

    class Scope < NodePolicy::Scope
      # Returns an Array of calendars within the given scope that
      # the user can create events on, according to the EventPolicy.
      def resolve_for_create
        resolve.select do |calendar|
          sample_event = Event.new(creator: user)
          sample_eventlet = Eventlet.new(event: sample_event, calendar: calendar)
          EventletPolicy.new(user, sample_eventlet).create?
        end
      end
    end

    def index?
      active_admin_or?(:calendar_coordinator)
    end

    def show?
      active_admin_or?(:calendar_coordinator)
    end

    def create?
      active_admin_or?(:calendar_coordinator)
    end

    def update?
      active_admin_or?(:calendar_coordinator)
    end

    def destroy?
      !calendar.events? && !calendar.system? && active_admin_or?(:calendar_coordinator)
    end

    def activate?
      calendar.inactive? && active_admin_or?(:calendar_coordinator)
    end

    def deactivate?
      calendar.active? && active_admin_or?(:calendar_coordinator)
    end

    def permitted_attributes
      base = %i[default_calendar_view abbrv name color
        photo_new_signed_id photo_destroy group_id selected_by_default]
      base.concat(%i[meal_hostable guidelines allow_overlap]) unless calendar.system?
      base
    end

    # The charge fields, which go to Calendars::RateForm. System calendars don't charge.
    def permitted_rate_attributes
      calendar.system? ? [] : %i[type_id charge_per rate]
    end
  end
end
