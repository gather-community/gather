# frozen_string_literal: true

module Admin
  # Sends an announcement (see Admin::Announcement): first the emails, one per admin, then the forum post.
  #
  # If an email fails, the whole announcement is marked as an error and the forum post isn't made, since
  # a post about something admins weren't told would be confusing. Admins earlier in the list may
  # already have got the email; error_message says how many.
  #
  # If the forum post fails, the emails have still gone out, so the announcement is marked
  # sent_email_only. That's terminal: there's no retrying the post.
  #
  # Doesn't retry. Retrying after a failure partway through would email some admins twice.
  class AnnouncementJob < ApplicationJob
    def perform(announcement_id)
      announcement = Announcement.find(announcement_id)
      return unless announcement.pending?

      count = send_emails(announcement)
      return if count.nil?

      announcement.update!(recipient_count: count, sent_at: Time.current)
      post_to_forum(announcement)
    end

    private

    # Returns the number of emails sent, or nil if one failed.
    def send_emails(announcement)
      recipients = announcement.recipients
      recipients.each_with_index do |user, i|
        ActsAsTenant.with_tenant(user.cluster) do
          AnnouncementMailer.with(recipient: user).announcement(announcement).deliver_now
        end
      rescue => e
        Gather::ErrorReporter.instance.report(e, data: {announcement_id: announcement.id, user_id: user.id})
        announcement.update!(status: :error, recipient_count: i, sent_at: (Time.current if i.positive?),
          error_message: I18n.t("admin.announcements.errors.email", email: user.email, sent: i,
            total: recipients.size, error: "#{e.class}: #{e.message}", locale: :en))
        return nil
      end
      recipients.size
    end

    def post_to_forum(announcement)
      sender = ActsAsTenant.without_tenant { announcement.sender }
      raise SupportForum::Error, "The sender no longer exists" if sender.nil?
      url = ActsAsTenant.with_tenant(sender.cluster) do
        SupportForum::Client.new(test_mode: announcement.test_mode?).post_topic(
          user: sender, title: announcement.full_subject, raw: announcement.forum_body
        )
      end
      announcement.update!(status: :sent, forum_post_url: url)
    rescue => e
      Gather::ErrorReporter.instance.report(e, data: {announcement_id: announcement.id})
      announcement.update!(status: :sent_email_only,
        error_message: I18n.t("admin.announcements.errors.forum", error: e.message, locale: :en))
    end
  end
end
