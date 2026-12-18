# frozen_string_literal: true

# == Schema Information
#
# Table name: admin_announcements
#
#  id              :bigint           not null, primary key
#  body            :text             not null
#  error_message   :text
#  forum_post_url  :string(2048)
#  recipient_count :integer
#  sent_at         :datetime
#  signature       :string(255)      not null
#  status          :string           default("draft"), not null
#  subject         :string(200)      not null
#  test_mode       :boolean          default(FALSE), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  sender_id       :bigint
#
module Admin
  # An announcement from the Gather team to every admin in every cluster. It goes out by email (a required
  # notification admins can't turn off) and is also posted to the support forum's Announcements category.
  #
  # Not tenant-scoped: announcements span clusters, like community signups.
  #
  # Statuses:
  # - draft: written and previewed, but not sent.
  # - pending: the send job is queued or running.
  # - sent: the emails went out and the forum post was made.
  # - sent_email_only: the emails went out but the forum post failed (error_message says why). Terminal.
  # - error: sending the emails failed (error_message says why). Some admins may have got it.
  #
  # In test mode, the email goes only to the sender and the post goes to the forum's admin-only Testing
  # category.
  class Announcement < ApplicationRecord
    SUBJECT_MAX_LENGTH = 200
    BODY_MAX_LENGTH = 20_000

    # The forum's default minimum lengths for a topic title and a post (min_topic_title_length and
    # min_post_length). Anything shorter would be rejected there.
    SUBJECT_MIN_LENGTH = 15
    BODY_MIN_LENGTH = 20

    enum :status, {draft: "draft", pending: "pending", sent: "sent", sent_email_only: "sent_email_only",
                   error: "error"}

    belongs_to :sender, class_name: "User", optional: true

    scope :newest_first, -> { order(Arel.sql("COALESCE(sent_at, created_at) DESC"), id: :desc) }

    # Whether the forum post was made or attempted, i.e. the emails went out.
    def email_sent?
      sent? || sent_email_only?
    end

    # When it was sent, or for one not sent yet, when it was written.
    def date_time
      sent_at || created_at
    end

    # The people the email goes to: in test mode the sender, otherwise every active admin, cluster admin
    # and super admin in every cluster. Uses Notifications::Recipients, like every other notification, so
    # the count shown on the form is the number who actually get it. One user per email address.
    def recipients
      ActsAsTenant.without_tenant do
        users = test_mode? ? [sender].compact : self.class.admins.to_a
        Notifications::Recipients.resolve(users, kind: :gather_announcement).uniq { |u| u.email.downcase }
      end
    end

    def self.admins
      User.active.real.non_placeholder.adults
        .where(id: User.joins(:roles).where(roles: {name: User::ADMIN_ROLES.map(&:to_s)}))
    end

    # The subject as sent: by email, on the forum and as shown in the admin pages. Prefixed with
    # "[TEST]" in test mode.
    def full_subject
      test_mode? ? I18n.t("admin.announcements.email.test_subject", subject: subject, locale: :en) : subject
    end

    # The email's full text: the body, the signature, and the note that admins can't opt out.
    def email_body
      [forum_body, I18n.t("admin.announcements.email.footer", locale: :en)].join("\n\n")
    end

    # The forum post's text: the body and the signature, without the opt-out note.
    def forum_body
      [body.rstrip, I18n.t("admin.announcements.email.signature", name: signature, locale: :en)].join("\n\n")
    end

    def self.signature_for(user)
      "#{user.first_name} #{user.last_name.first}."
    end
  end
end
