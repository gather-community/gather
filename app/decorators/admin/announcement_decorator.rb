# frozen_string_literal: true

module Admin
  class AnnouncementDecorator < ApplicationDecorator
    # A kind's label is its notification preference's label, so the form and the notification settings
    # page call it the same thing.
    def self.kind_label(kind)
      I18n.t("notifications.preferences.kinds.#{Announcement::NOTIFICATION_KINDS.fetch(kind.to_s)}")
    end

    delegate_all

    STATUS_LABEL_CLASSES = {draft: "default", pending: "info", sent: "success", error: "danger"}.freeze

    def status_label
      h.content_tag(:span, h.t("admin.announcements.statuses.#{status}"),
        class: "label label-#{STATUS_LABEL_CLASSES.fetch(status.to_sym)} status-#{status}")
    end

    # Who it goes to, given how many recipients there are: the count and the roles chosen. In test mode
    # that's only the sender. With no count (a draft's show page), just the roles.
    def to_text(count)
      return h.t("admin.announcements.to_test", email: sender&.email) if test_mode?
      return roles_text if count.nil?
      h.t("admin.announcements.to", count: count, roles: roles_text)
    end

    # The roles chosen, e.g. "Admin, Cluster Admin, Super Admin", or "All users".
    def roles_text
      return h.t("admin.announcements.all_users") if all_users?
      recipient_roles.map { |role| h.t("roles.#{role}") }.join(", ")
    end

    def kind_text
      self.class.kind_label(kind)
    end

    # [label, value] pairs for the To checkboxes, e.g. "Admin (12)". `counts` is
    # Announcement.recipient_role_counts.
    def recipient_role_options(counts)
      Announcement::RECIPIENT_ROLE_OPTIONS.map do |role|
        name = (role == Announcement::ALL_USERS) ? h.t("admin.announcements.all_users") : h.t("roles.#{role}")
        [h.t("admin.announcements.form.role_option", role: name, count: counts[role]), role]
      end
    end

    # [label, value] pairs for the Type radio buttons, each saying whether people can opt out of it,
    # e.g. "Changes in Gather functionality that might affect you (users can opt out)".
    def kind_options
      Announcement.kinds.keys.map do |kind|
        label = self.class.kind_label(kind)
        if Notifications::Catalog.find(Announcement::NOTIFICATION_KINDS.fetch(kind)).configurable?
          [h.t("admin.announcements.form.kind_option.opt_out", kind: label), kind]
        else
          [h.t("admin.announcements.form.kind_option.no_opt_out", kind: label), kind]
        end
      end
    end

    # Everything the email adds below the body if the announcement were of the given kind, for the form.
    def footer_preview(kind)
      copy = object.dup.tap { |a| a.kind = kind }
      [copy.email_footer, copy.settings_footer_preview].join("\n\n")
    end

    def date_time_formatted
      h.l(date_time)
    end

    def sender_name
      sender ? sender.decorate.full_name : h.t("admin.announcements.deleted_sender")
    end

    def show_action_link_set
      ActionLinkSet.new(
        ActionLink.new(object, :edit, icon: "pencil", path: h.edit_admin_announcement_path(object),
          permitted: h.policy(object).edit?),
        ActionLink.new(object, :preview, icon: "eye", path: h.preview_admin_announcement_path(object),
          permitted: h.policy(object).preview?)
      )
    end
  end
end
