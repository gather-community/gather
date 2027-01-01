# frozen_string_literal: true

# == Schema Information
#
# Table name: calendar_nodes
#
#  id                    :integer          not null, primary key
#  abbrv                 :string(6)
#  allow_overlap         :boolean          default(TRUE), not null
#  cluster_id            :integer          not null
#  color                 :string(7)
#  community_id          :integer          not null
#  created_at            :datetime         not null
#  deactivated_at        :datetime
#  default_calendar_view :string           default("week"), not null
#  group_id              :bigint
#  guidelines            :text
#  meal_hostable         :boolean          default(FALSE), not null
#  name                  :string(24)       not null
#  rank                  :integer
#  selected_by_default   :boolean          default(FALSE), not null
#  type                  :string           not null
#  updated_at            :datetime         not null
#
module Calendars
  # An event calendar.
  class Calendar < Node
    include AttachmentFormable
    include SemicolonDisallowable
    include CalendarSearchConfig

    DEFAULT_CALENDAR_VIEWS = %i[week month].freeze
    COLORS = %w[#68adb1 #c67033 #910843 #d63679 #424ea8 #7c4d17 #a8982b #97a90e #308c58 #4795d3
                #2559aa #6e43a1 #a22084 #e42215 #e8590e #bc9300 #b5a803 #6faf49 #3e80c6 #e893be
                #3a231d #5b7827]

    belongs_to :group, class_name: "Calendars::Group", inverse_of: :calendars
    has_many :guideline_inclusions, class_name: "Calendars::GuidelineInclusion", dependent: :destroy
    has_many :shared_guidelines, through: :guideline_inclusions
    has_many :events, inverse_of: :calendar, class_name: "Calendars::Event",
                      dependent: :destroy
    has_many :protocolings, class_name: "Calendars::Protocoling", inverse_of: :calendar,
                            foreign_key: "calendar_id", dependent: :destroy
    has_many :protocols, through: :protocolings
    # After events, so their bookings are gone before the rates they were booked under.
    has_many :rates, class_name: "Calendars::Rate", inverse_of: :calendar, dependent: :destroy

    has_one_attached :photo
    accepts_attachment_via_form :photo

    normalize_attributes :color, with: :downcase

    validates :photo, content_type: {in: %w[image/jpg image/jpeg image/png image/gif]},
                      file_size: {max: Settings.photos.max_size_mb.megabytes}
    validates :abbrv, presence: true, if: :meal_hostable?
    validates :color, presence: true, format: {with: /\A#[0-9a-f]{6}\z/}
    validate :overlap_allowed_while_repeating_events

    disallow_semicolons :name

    scope :meal_hostable, -> { where(meal_hostable: true) }
    scope :non_system, -> { where(type: "Calendars::Calendar") }

    delegate :name, to: :community, prefix: true

    # Selects the least-used colors in the color set, for the given community
    def self.least_used_colors(community)
      counts = COLORS.map { |c| [c, 0] }.to_h
      in_community(community).each { |c| counts[c.color] += 1 if counts[c.color] }
      min_count = counts.values.min
      counts.map { |color, count| count == min_count ? color : nil }.compact
    end

    # Available event kinds. Returns nil if none are defined.
    def kinds
      (community.settings.calendars.kinds || "").split(/\s*,\s*/).presence
    end

    def event_count
      attributes["event_count"] || events.count
    end

    def events?
      event_count.positive?
    end

    def guidelines?
      all_guidelines.present?
    end

    def photo?
      photo.attached?
    end

    def group?
      false
    end

    def system?
      false
    end

    def all_day_allowed?
      true
    end

    # Repeating events are only allowed where no occurrence can clash with anything: on a calendar that
    # allows overlaps, with none of the protocol rules a series can't keep to
    # (Protocol::RECURRENCE_BLOCKING_RULES).
    def allows_recurring_events?
      recurrence_blockers.empty?
    end

    # Why repeating events aren't allowed here, as symbols: :overlap_not_allowed and/or the names of
    # the protocol rules that block them. Empty if they're allowed.
    def recurrence_blockers
      blockers = allow_overlap? ? [] : [:overlap_not_allowed]
      rules = Protocol.matching(self, :any).flat_map do |protocol|
        Protocol::RECURRENCE_BLOCKING_RULES.select { |rule| protocol[rule].present? }
      end
      blockers + rules.uniq
    end

    # Whether a repeating event on this calendar has an occurrence today or later. Series that have
    # ended don't hold the calendar to the rules above.
    def upcoming_recurring_events?
      persisted? && Event.recurring_through(Time.zone.today)
        .exists?(id: Eventlet.where(calendar_id: id).select(:event_id))
    end

    # The newest entry in the rate history, or nil if the calendar has never charged.
    def current_rate
      rates.newest_first.first
    end

    # The rate a booking made now is charged at, or nil if the calendar doesn't charge.
    def charging_rate
      current_rate&.then { |r| r.charging? ? r : nil }
    end

    # The rate in effect when an occurrence starting at the given time starts, or nil if none charges.
    def charging_rate_at(time)
      rates.in_effect_at(time).first&.then { |r| r.charging? ? r : nil }
    end

    def in_group?
      group.present?
    end

    # Concatenates own guidelines and shared guidelines together
    # Returns empty string if no guidelines.
    def all_guidelines
      return @all_guidelines if @all_guidelines

      own = guidelines.presence
      shared = shared_guidelines.map(&:body)
      all = ([own] + shared).compact.map(&:strip)
      @all_guidelines = all.join("\n\n---\n\n")
    end

    private

    def overlap_allowed_while_repeating_events
      return if allow_overlap? || !will_save_change_to_allow_overlap?
      errors.add(:allow_overlap, :repeating_events) if upcoming_recurring_events?
    end
  end
end
