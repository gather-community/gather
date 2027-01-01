# frozen_string_literal: true

module Admin
  # An announcement from the Gather team to one person (see Admin::Announcement). Sent one per recipient so
  # nobody sees anyone else's address, and because functionality announcements are a configurable
  # notification, which carries a one-click unsubscribe link for its one recipient.
  #
  # There's an action per kind of announcement, since each is its own kind of notification in
  # Notifications::Catalog. They all use the same template.
  #
  # Rendered in English whatever the recipient's language: the sender writes the body in English, and the
  # signature and footer around it should match it.
  class AnnouncementMailer < ApplicationMailer
    def functionality(announcement)
      announce(announcement)
    end

    def legal(announcement)
      announce(announcement)
    end

    def role_updates(announcement)
      announce(announcement)
    end

    private

    def announce(announcement)
      @announcement = announcement
      @recipient = recipient
      @community = recipient.community
      # The announcement's own footer already starts with a "-- " line, so the layout doesn't add another.
      @footer_started = true
      I18n.with_locale(:en) do
        mail(to: recipient, subject: announcement.full_subject, template_name: "announcement")
      end
    end
  end
end
