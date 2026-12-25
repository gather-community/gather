# frozen_string_literal: true

module Admin
  # Sends an announcement (see Admin::Announcement): first the forum post, then the emails, one per
  # person, each with a link to the post.
  #
  # Any failure stops the send and marks the announcement as an error:
  # - If the forum post fails, no emails go out, so nothing has been announced yet.
  # - If an email fails, the forum post is up and people earlier in the list may already have got the
  #   email. error_message says how many.
  #
  # Doesn't retry. Retrying after a failure partway through would post twice or email some people twice.
  class AnnouncementJob < ApplicationJob
    def perform(announcement_id)
      announcement = Announcement.find(announcement_id)
      return unless announcement.pending?
      return unless post_to_forum(announcement)

      count = send_emails(announcement)
      announcement.update!(status: :sent, recipient_count: count, sent_at: Time.current) if count
    end

    private

    # Saves the post's URL, which the emails link to. Returns false if the post failed.
    def post_to_forum(announcement)
      sender = ActsAsTenant.without_tenant { announcement.sender }
      raise SupportForum::Error, "The sender no longer exists" if sender.nil?
      url = ActsAsTenant.with_tenant(sender.cluster) do
        SupportForum::Client.new(test_mode: announcement.test_mode?).post_topic(
          user: sender, title: announcement.full_subject, raw: announcement.forum_body
        )
      end
      announcement.update!(forum_post_url: url)
      true
    rescue => e
      Gather::ErrorReporter.instance.report(e, data: {announcement_id: announcement.id})
      announcement.update!(status: :error,
        error_message: I18n.t("admin.announcements.errors.forum", error: e.message, locale: :en))
      false
    end

    # Returns the number of emails sent, or nil if one failed.
    def send_emails(announcement)
      recipients = announcement.recipients
      recipients.each_with_index do |user, i|
        ActsAsTenant.with_tenant(user.cluster) do
          # The mailer has an action per kind ("functionality", "legal"), set by the kind enum.
          AnnouncementMailer.with(recipient: user).public_send(announcement.kind, announcement).deliver_now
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
  end
end
