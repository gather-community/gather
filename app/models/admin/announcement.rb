# frozen_string_literal: true

# == Schema Information
#
# Table name: admin_announcements
#
#  id              :bigint           not null, primary key
#  body            :text             not null
#  error_message   :text
#  forum_post_url  :string(2048)
#  kind            :string           default("functionality"), not null
#  recipient_count :integer
#  recipient_roles :string           default([]), not null, is an Array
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
  # An announcement from the Gather team to the users with chosen roles in every cluster, or to all users.
  # It's posted to the support forum's Announcements category, then emailed with a link to the post.
  #
  # Not tenant-scoped: announcements span clusters, like community signups.
  #
  # Kinds, which decide the notification kind the email belongs to:
  # - functionality: changes in how Gather works. People can turn these off.
  # - legal: changes to the privacy policy, terms of use or other legal matters. These can't be turned off.
  # - role_updates: important matters for people with the chosen roles, e.g. for admins. These can't be
  #   turned off either. They can't go to all users (admin_announcements_role_updates_roles constraint),
  #   since the email names the roles the person holds.
  #
  # Statuses:
  # - draft: written and previewed, but not sent.
  # - pending: the send job is queued or running.
  # - sent: the forum post was made and the emails went out.
  # - error: the forum post or an email failed (error_message says which). If the post failed, no emails
  #   went out. If an email failed, some people may have got it.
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

    # Stored in recipient_roles in place of role names to send to every user.
    ALL_USERS = "all_users"
    RECIPIENT_ROLE_OPTIONS = [ALL_USERS, *User::ROLES.map(&:to_s)].freeze
    DEFAULT_RECIPIENT_ROLES = User::ADMIN_ROLES.map(&:to_s).freeze

    # The notification kind (see Notifications::Catalog) and mailer action for each kind of announcement.
    NOTIFICATION_KINDS = {
      "functionality" => :gather_functionality,
      "legal" => :gather_legal,
      "role_updates" => :role_updates
    }.freeze

    enum :status, {draft: "draft", pending: "pending", sent: "sent", error: "error"}
    enum :kind, {functionality: "functionality", legal: "legal", role_updates: "role_updates"}, prefix: true

    belongs_to :sender, class_name: "User", optional: true

    scope :newest_first, -> { order(Arel.sql("COALESCE(sent_at, created_at) DESC"), id: :desc) }

    # The users with any of the given roles in any cluster, or every user for ALL_USERS. Only active, real
    # people: no fake users and no "Deleted Member" placeholders. Nobody in a deactivated community, whatever
    # the kind of announcement, even though deactivating a community leaves its users active.
    def self.users_with_roles(roles)
      roles = Array.wrap(roles).map(&:to_s)
      base = User.active.real.non_placeholder
        .where(household_id: Household.where(community_id: Community.active.select(:id)).select(:id))
      return base if roles.include?(ALL_USERS)
      base.where(id: User.joins(:roles).where(roles: {name: roles}))
    end

    # How many users each recipient role option covers, for the form. Counted before opt-outs and before
    # people sharing an email address are merged, so the preview's count can be a little lower.
    def self.recipient_role_counts
      ActsAsTenant.without_tenant do
        RECIPIENT_ROLE_OPTIONS.index_with { |role| users_with_roles(role).count }
      end
    end

    def self.signature_for(user)
      "#{user.first_name} #{user.last_name.first}."
    end

    def notification_kind
      NOTIFICATION_KINDS.fetch(kind)
    end

    def all_users?
      recipient_roles.include?(ALL_USERS)
    end

    # When it was sent, or for one not sent yet, when it was written.
    def date_time
      sent_at || created_at
    end

    # The people the email goes to: in test mode the sender, otherwise everyone with the chosen roles in
    # every cluster. Uses Notifications::Recipients, like every other notification, so people who turned
    # off functionality announcements are left out and the count in the preview is the number who
    # actually get it. One user per email address.
    def recipients
      ActsAsTenant.without_tenant do
        users = test_mode? ? [sender].compact : self.class.users_with_roles(recipient_roles).to_a
        Notifications::Recipients.resolve(users, kind: notification_kind).uniq { |u| u.email.downcase }
      end
    end

    # The subject as sent: by email, on the forum and as shown in the admin pages. Prefixed with
    # "[TEST]" in test mode.
    def full_subject
      test_mode? ? email_t("test_subject", subject: subject) : subject
    end

    # The email's full text: the body, then email_footer. See email_footer for `recipient`.
    def email_body(recipient = nil)
      [body.rstrip, email_footer(recipient)].join("\n\n")
    end

    # What's added below the body in the email: the signature, then after a "-- " line (the usual mark
    # for where an email's footer starts) a link to the forum post and why the person is getting it.
    # Before it's sent there's no post yet, so it says where the link will go. The mailer layout adds a
    # link to the person's notification settings after this, without a "-- " of its own (see
    # AnnouncementMailer).
    #
    # For role updates, the why note names the recipient's roles and community. With no recipient (the
    # form and the preview), it has placeholders for them.
    def email_footer(recipient = nil)
      link = forum_post_url || email_t("forum_link_placeholder")
      footnotes = [email_t("forum_link", url: link), why_note(recipient)].join("\n\n")
      "#{signature_line}\n\n-- \n\n#{footnotes}"
    end

    # The line the mailer layout adds below email_footer, linking to the person's notification settings.
    # Each person gets their own link, so previews show where it goes.
    def settings_footer_preview
      I18n.t("layouts.mailer.notification_settings", url: email_t("settings_link_placeholder"), locale: :en)
    end

    # The forum post's text: the body and the signature. The forum link and why-you're-getting-this note
    # only make sense in an email.
    def forum_body
      [body.rstrip, signature_line].join("\n\n")
    end

    private

    def why_note(recipient)
      return email_t("why.#{kind}") unless kind_role_updates?
      if recipient.nil?
        return email_t("why.role_updates", roles: email_t("why.roles_placeholder"),
          community: email_t("why.community_placeholder"))
      end
      roles = recipient_roles_held_by(recipient)
      # Recipients are found by the chosen roles, so this means the wrong person is getting it.
      raise ArgumentError, "User #{recipient.id} has none of announcement #{id}'s roles" if roles.empty?
      names = roles.map { |role| I18n.t("roles.#{role}", locale: :en) }.to_sentence(locale: :en)
      email_t("why.role_updates", roles: email_t("why.roles", count: roles.size, roles: names),
        community: recipient.community.name)
    end

    # The chosen roles the user has, in User::ROLES order. In test mode the sender gets it whatever
    # roles were chosen, so it's every role they have.
    def recipient_roles_held_by(user)
      chosen = test_mode? ? User::ROLES : recipient_roles.map(&:to_sym)
      User::ROLES.select { |role| chosen.include?(role) && user.global_role?(role) }
    end

    def signature_line
      email_t("signature", name: signature)
    end

    # The email is in English whatever the recipient's language, to match the body the sender writes.
    def email_t(key, **options)
      I18n.t("admin.announcements.email.#{key}", **options, locale: :en)
    end
  end
end
