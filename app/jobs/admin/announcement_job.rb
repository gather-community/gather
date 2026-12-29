# frozen_string_literal: true

module Admin
  # Sends an announcement (see Admin::Announcement): first the forum post, then the emails, one per
  # person, each with a link to the post.
  #
  # Failures:
  # - If the forum post fails, no emails go out, so nothing has been announced yet. The announcement is
  #   marked as an error.
  # - If an email fails, it's reported to Sentry and the rest still go out, so one bad address can't
  #   keep an all-users announcement from thousands of people. The announcement is still sent, and
  #   error_message says how many failed. Only if every email fails (most likely the mail setup is
  #   broken) is it marked as an error.
  #
  # Doesn't retry. Retrying after a failure partway through would post twice or email some people twice.
  class AnnouncementJob < ApplicationJob
    def perform(announcement_id)
      announcement = Announcement.find(announcement_id)
      return unless announcement.pending?
      return unless post_to_forum(announcement)

      send_emails(announcement)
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

    def send_emails(announcement)
      recipients = announcement.recipients
      failures = []
      recipients.each do |user|
        ActsAsTenant.with_tenant(user.cluster) do
          # The mailer has an action per kind ("functionality", "legal", "role_updates"), set by the kind
          # enum.
          AnnouncementMailer.with(recipient: user).public_send(announcement.kind, announcement).deliver_now
        end
      rescue => e
        Gather::ErrorReporter.instance.report(e, data: {announcement_id: announcement.id, user_id: user.id})
        failures << [user, e]
      end
      record_result(announcement, total: recipients.size, failures: failures)
    end

    def record_result(announcement, total:, failures:)
      sent = total - failures.size
      attribs = {recipient_count: sent}
      if failures.any?
        user, error = failures.first
        attribs[:error_message] = I18n.t("admin.announcements.errors.email", count: failures.size,
          total: total, email: user.email, error: "#{error.class}: #{error.message}", locale: :en)
      end
      if sent.zero? && total.positive?
        announcement.update!(status: :error, **attribs)
      else
        announcement.update!(status: :sent, sent_at: Time.current, **attribs)
      end
    end
  end
end
