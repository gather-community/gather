# frozen_string_literal: true

module Notifications
  # Lists every kind of notification Gather sends, and where each one appears on the notification
  # preferences page.
  #
  # Every mailer action must belong to exactly one kind. ApplicationMailer#mail raises for an action that
  # isn't listed here, and spec/models/notifications/catalog_spec.rb checks all of them.
  #
  # There are three types of kind:
  # - configurable: listed on the page with a checkbox. Users can turn it off.
  # - required: listed on the page with a checked, disabled checkbox. Can't be turned off.
  # - internal: never goes to community members (applicants, Gather operators), so not on the page.
  #
  # `include_inactive` says who gets the notification when some recipients are inactive users:
  # - :never (default): inactive users are left out.
  # - :if_no_active: inactive users get it only if none of the recipients are active.
  # - :always: inactive users get it too.
  #
  # Labels live in notifications.yml under notifications.preferences.kinds.
  class Catalog
    TYPES = %i[configurable required internal].freeze
    SECTIONS = %i[account meals work billing gather].freeze
    CHANNELS = %i[email].freeze

    INCLUDE_INACTIVE_OPTIONS = %i[never if_no_active always].freeze

    Kind = Struct.new(:key, :type, :section, :mailer_actions, :audience, :include_inactive,
      keyword_init: true) do
      def initialize(**)
        super
        self.include_inactive ||= :never
      end

      def configurable?
        type == :configurable
      end

      def required?
        type == :required
      end

      # Whether this kind should be shown on the given user's preferences page.
      def visible_to?(user)
        return false if type == :internal
        audience.nil? || audience.call(user)
      end
    end

    # Mailer action names like "MealMailer#meal_reminder" aren't user-facing text.
    # rubocop:disable Gather/HardCodedString
    # In page order: kinds are shown in this order within each section.
    KINDS = [
      Kind.new(key: :account_access, type: :required, section: :account,
        mailer_actions: %w[AuthMailer#reset_password_instructions AuthMailer#cant_reset_password
          AuthMailer#confirmation_instructions AuthMailer#sign_in_invitation
          AuthMailer#google_id_changed AuthMailer#google_id_cleared]),

      Kind.new(key: :meal_reminder, type: :configurable, section: :meals,
        mailer_actions: %w[MealMailer#meal_reminder]),
      Kind.new(key: :meal_role_reminder, type: :configurable, section: :meals,
        mailer_actions: %w[MealMailer#role_reminder]),
      Kind.new(key: :cook_menu_reminder, type: :configurable, section: :meals,
        mailer_actions: %w[MealMailer#cook_menu_reminder]),
      Kind.new(key: :meal_worker_change, type: :configurable, section: :meals,
        mailer_actions: %w[MealMailer#worker_change_notice]),
      Kind.new(key: :meal_message, type: :required, section: :meals,
        mailer_actions: %w[MealMailer#normal_message MealMailer#cancellation_message]),

      Kind.new(key: :job_reminder, type: :configurable, section: :work,
        mailer_actions: %w[WorkMailer#job_reminder]),
      Kind.new(key: :job_choosing_notice, type: :configurable, section: :work,
        mailer_actions: %w[WorkMailer#job_choosing_notice]),

      Kind.new(key: :statement_notice, type: :required, section: :billing,
        include_inactive: :if_no_active,
        mailer_actions: %w[AccountMailer#statement_notice]),
      Kind.new(key: :statement_reminder, type: :configurable, section: :billing,
        include_inactive: :if_no_active,
        mailer_actions: %w[AccountMailer#statement_reminder]),
      # Required: it's about money the member has already committed to with a repeating booking.
      Kind.new(key: :calendar_rate_change, type: :required, section: :billing,
        mailer_actions: %w[Calendars::RateMailer#rate_change]),

      # Announcements from the Gather team (Admin::Announcement), to everyone or to chosen roles. Role
      # updates below are announcements too.
      Kind.new(key: :gather_functionality, type: :configurable, section: :gather,
        mailer_actions: %w[Admin::AnnouncementMailer#functionality]),
      Kind.new(key: :gather_legal, type: :required, section: :gather,
        mailer_actions: %w[Admin::AnnouncementMailer#legal]),
      # Everything Gather tells people because of a role they have: notices to a community's admins about
      # the community's own account, and announcements to chosen roles. One kind, so the preferences page
      # has one line for it rather than one per feature. Listed for anyone with a role.
      Kind.new(key: :role_updates, type: :required, section: :gather,
        mailer_actions: %w[Admin::AnnouncementMailer#role_updates Communities::InactivityMailer#warning
          Messaging::RegistrationMailer#approved Messaging::RegistrationMailer#failed],
        audience: ->(user) { User::ROLES.any? { |role| user.global_role?(role) } }),
      # Requests only go out during a community's Drive migration, so only list it in those communities.
      Kind.new(key: :gdrive_migration_request, type: :required, section: :gather,
        include_inactive: :always,
        mailer_actions: %w[GDrive::Migration::Mailer#migration_request],
        audience: ->(user) { user.community.gdrive_migration_operation.present? }),

      Kind.new(key: :community_signup, type: :internal,
        mailer_actions: %w[Communities::SignupMailer#notify_approvers
          Communities::SignupMailer#application_approved
          Communities::SignupMailer#application_denied Communities::SignupMailer#approval_created
          Communities::SignupMailer#approval_failed]),
      Kind.new(key: :operator, type: :internal,
        mailer_actions: %w[SystemMailer#inactivity_warning_summary TestMailer#test_mail])
    ].freeze
    # rubocop:enable Gather/HardCodedString

    BY_KEY = KINDS.index_by(&:key).freeze
    BY_MAILER_ACTION = KINDS.flat_map { |k| k.mailer_actions.map { |a| [a, k] } }.to_h.freeze

    def self.all
      KINDS
    end

    def self.find(key)
      BY_KEY[key.to_sym] || raise(ArgumentError, "Unknown notification kind: #{key}")
    end

    def self.for_mailer_action(mailer_class, action)
      BY_MAILER_ACTION["#{mailer_class.name}##{action}"]
    end

    def self.configurable
      KINDS.select(&:configurable?)
    end

    def self.required
      KINDS.select(&:required?)
    end

    # Kinds shown on the preferences page, configurable and required, in catalog order.
    def self.listed
      KINDS.select { |k| k.configurable? || k.required? }
    end
  end
end
