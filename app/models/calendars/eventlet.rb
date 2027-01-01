# frozen_string_literal: true

# == Schema Information
#
# Table name: calendar_eventlets
#
#  id           :bigint           not null, primary key
#  cluster_id   :bigint           not null
#  event_id     :bigint           not null
#  calendar_id  :bigint           not null
#  start_offset :integer          not null, default: 0
#  end_offset   :integer          not null, default: 0
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#
module Calendars
  class Eventlet < ApplicationRecord
    acts_as_tenant :cluster

    MAX_OFFSET_SECONDS = 12.hours.to_i

    attr_accessor :guidelines_ok

    # For system calendar event exports. See the reader method below.
    attr_writer :uid

    # Set on transient recurring-occurrence eventlets by EventFinder to identify which occurrence
    # this represents (the original, pre-override start time). Used by EventletSerializer to
    # include the occurrence in the show-page URL so the controller knows which one was clicked.
    attr_accessor :occurrence_start

    # For system calendars event exports. See the reader method below.
    attr_writer :location

    # Used by system calendars. Holds either a URL or
    # an object that this event should link to.
    # objects are preferred so that the system calendar classes don't have to be responsible
    # for generating URLs/paths.
    attr_accessor :linkable

    belongs_to :event, class_name: "Calendars::Event", inverse_of: :eventlets
    belongs_to :calendar, class_name: "Calendars::Calendar", inverse_of: :eventlets
    # The rate a booking that doesn't repeat was made under (see Calendars::Rate). Nil if the calendar didn't
    # charge then. A recurring booking's occurrences are charged at the rate in effect when each starts.
    belongs_to :calendar_rate, class_name: "Calendars::Rate", inverse_of: :eventlets
    has_many :charges, class_name: "Calendars::EventletCharge", inverse_of: :eventlet, dependent: :delete_all
    has_many :eventlet_overrides, class_name: "Calendars::EventletOverride", inverse_of: :eventlet,
      dependent: :destroy

    # An offset beyond MAX_OFFSET_SECONDS falls outside the window the `between` scope and EventFinder
    # pre-filter on, which would make the eventlet silently vanish from the grid. That bound is a data
    # invariant enforced for every writer by a DB check constraint (see the migration that adds
    # eventlet_start/end_offset_within_bounds); EventletForm#offsets_within_range gives the friendly
    # message on the drag path before the constraint is ever reached.
    before_save :assert_start_before_end
    before_save :set_calendar_rate
    before_save :assert_calendar_allows_recurrence

    delegate :name, :kind, :meal?, :meal_id, :creator, :creator_id, :group, :note, to: :event
    delegate :all_day, :all_day?, to: :event

    # Satisfies ducktype expected by policies. Prefer more explicit variants creator_community
    # and sponsor_community on Event for other uses.
    delegate :community, to: :calendar, allow_nil: true

    delegate :community_id, :color, to: :calendar
    delegate :name, to: :calendar, prefix: true
    delegate :access_level, :fixed_start_time?, :fixed_end_time?, :requires_kind?, to: :rule_set

    # Loose pre-filter expands the window by MAX_OFFSET_SECONDS so the conditions are sargable
    # (uses indexes on calendar_events.starts_at and .ends_at). Tight filters then eliminate
    # false positives introduced by the expansion.
    scope :between, ->(range) {
      joins(:event)
        .where("calendar_events.starts_at < ? AND calendar_events.ends_at > ?",
          range.last + MAX_OFFSET_SECONDS,
          range.first - MAX_OFFSET_SECONDS)
        .where(
          "calendar_events.starts_at + (calendar_eventlets.start_offset * interval '1 second') < ?",
          range.last
        )
        .where(
          "calendar_events.ends_at + (calendar_eventlets.end_offset * interval '1 second') > ?",
          range.first
        )
    }

    # Builds a transient (non-persisted) eventlet representing a single occurrence of a recurring
    # series, anchored to a persisted base eventlet. Shared by EventFinder (bulk expansion) and
    # OccurrenceResolver (single-occurrence lookup) so the two paths can't diverge.
    #
    # occurrence_start is the original, pre-override start time (stable identity). starts_at/ends_at
    # are the resolved event times for this occurrence (after any EventOverride move); the offsets are
    # applied on top to get the displayed times.
    def self.build_occurrence(base_eventlet:, occurrence_start:, starts_at:, ends_at:,
      start_offset:, end_offset:)
      parent = base_eventlet.event
      transient_event = Event.new(
        name: parent.name, kind: parent.kind, note: parent.note, all_day: parent.all_day,
        creator: parent.creator, group: parent.group, meal_id: parent.meal_id,
        calendar: base_eventlet.calendar, starts_at: starts_at, ends_at: ends_at
      ).tap { |e| e.uid = "#{parent.id}_#{starts_at.to_i}" }

      new(event: transient_event, calendar: base_eventlet.calendar,
        start_offset: start_offset, end_offset: end_offset).tap do |occ|
        # UID is based on the original occurrence time so it stays stable even when moved.
        occ.uid = "#{parent.id}_#{occurrence_start.to_i}"
        occ.occurrence_start = occurrence_start
        # linkable points at the persisted base eventlet; the real series Event is reached via
        # linkable.event. This makes serializer/ical URLs naturally eventlet-centric.
        occ.linkable = base_eventlet
        occ.location = base_eventlet.location
      end
    end

    def uid
      # System calendars that make unpersisted events should set
      # uid or the export process will raise an error.
      persisted? ? id : @uid
    end

    # Location is an ephemeral attribute for now because you can't set it in the UI but it's useful for
    # exports. Usually the location is just the calendar name. But system calendars may want to set a more
    # useful location like the location of a meal or a job. We might make this available in the form later.
    def location
      # Explicit location will always be returned if it's set.
      @location || (persisted? ? calendar_name : nil)
    end

    def starts_at
      event.starts_at + start_offset.seconds
    end

    def ends_at
      event.ends_at + end_offset.seconds
    end

    def seconds
      ends_at - starts_at
    end

    def minutes
      (seconds.to_f / 1.minute).ceil
    end

    def days
      (seconds.to_f / 1.day).ceil
    end

    def future?
      starts_at.try(:future?)
    end

    # A transient recurring occurrence has no created_at of its own, so it asks its base eventlet:
    # "recently created" means the series was just made.
    def recently_created?
      base = linkable.is_a?(Eventlet) ? linkable : self
      base.created_at.present? && Time.current - base.created_at < 1.hour
    end

    def guidelines_ok?
      guidelines_ok == "1"
    end

    def single_day?
      ends_at.to_date == starts_at.to_date
    end

    def calendar_allows_overlap?
      calendar.allow_overlap?
    end

    # RuleSet needs to know `kind` to give a definitive answer on event permissions.
    # At event grid or event form load time, kind isn't known,
    # so some rules can't be applied until event submission.
    # But many protocols don't involve kind, and for those we can use the RuleSet to show things
    # about the RuleSet in the UI like the event form or the event grid.
    # In those cases, we can use a sample Event object with nil kind.
    def rule_set
      # Don't memoize this, it causes all kinds of bugs. Worth the performance hit.
      Rules::RuleSet.build_for(calendar: calendar, kind: kind)
    end

    private

    # A booking is made under the calendar's rate at the time, and keeps it (see Calendars::Rate). Moving it
    # to another calendar is a new booking there. Repeating bookings don't use it: each occurrence is
    # charged at the rate in effect when it starts.
    def set_calendar_rate
      return unless new_record? || will_save_change_to_calendar_id?
      self.calendar_rate = (calendar&.charging_rate unless event&.recurring? || event&.meal_id.present?)
    end

    # Adding a calendar to a repeating event needs that calendar to allow them. See
    # Event#assert_calendars_allow_recurrence for why this raises.
    def assert_calendar_allows_recurrence
      return unless event&.recurring?
      return unless new_record? || will_save_change_to_calendar_id?
      return if calendar.allows_recurring_events?
      raise "Calendar #{calendar_id} doesn't allow repeating events, so it can't be added to " \
        "event #{event_id}"
    end

    # The offsets are applied to the event's times independently, so a large start_offset paired with
    # a small end_offset can invert the eventlet even when the parent event's range is valid. This is
    # a data invariant no correct caller should reach (EventletForm rejects it with a user-facing
    # message first), so assert it loudly rather than add a validation error that could fail silently
    # if never surfaced — see CLAUDE.md "Invariants vs. validations".
    def assert_start_before_end
      return if event&.starts_at.blank? || event&.ends_at.blank?
      return if start_offset.blank? || end_offset.blank?
      return if ends_at > starts_at
      raise "Eventlet offsets would invert it: ends_at (#{ends_at}) is not after starts_at (#{starts_at})"
    end
  end
end
