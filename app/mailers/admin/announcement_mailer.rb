# frozen_string_literal: true

module Admin
  # An announcement from the Gather team to one admin (see Admin::Announcement). Sent one per recipient so
  # nobody sees the other admins' addresses.
  #
  # Rendered in English whatever the recipient's language: the sender writes the body in English, and the
  # signature and footer around it should match it.
  class AnnouncementMailer < ApplicationMailer
    def announcement(announcement)
      @announcement = announcement
      @community = recipient.community
      I18n.with_locale(:en) do
        mail(to: recipient, subject: announcement.full_subject)
      end
    end

    private

    # The body ends with its own note on why admins get this and can't opt out, so the layout's link to
    # the notification settings would only repeat it.
    def settings_footer?(_recipients, _kind)
      false
    end
  end
end
