# frozen_string_literal: true

module Admin
  class AnnouncementDecorator < ApplicationDecorator
    delegate_all

    STATUS_LABEL_CLASSES = {draft: "default", pending: "info", sent: "success", sent_email_only: "warning",
                            error: "danger"}.freeze

    def status_label
      h.content_tag(:span, h.t("admin.announcements.statuses.#{status}"),
        class: "label label-#{STATUS_LABEL_CLASSES.fetch(status.to_sym)} status-#{status}")
    end

    # Who it goes to, given how many recipients there are. In test mode that's only the sender.
    def to_text(count)
      return h.t("admin.announcements.to", count: count) unless test_mode?
      h.t("admin.announcements.to_test", email: sender&.email)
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
