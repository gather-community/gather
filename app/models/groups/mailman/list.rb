# frozen_string_literal: true

# == Schema Information
#
# Table name: group_mailman_lists
#
#  id                        :bigint           not null, primary key
#  additional_members        :jsonb
#  additional_senders        :jsonb
#  all_cmty_members_can_send :boolean          default(TRUE), not null
#  cluster_id                :bigint           not null
#  created_at                :datetime         not null
#  domain_id                 :bigint           not null
#  group_id                  :bigint           not null
#  last_synced_at            :datetime
#  managers_can_administer   :boolean          default(FALSE), not null
#  managers_can_moderate     :boolean          default(FALSE), not null
#  name                      :string           not null
#  remote_id                 :string
#  updated_at                :datetime         not null
#
module Groups
  module Mailman
    # Models a Mailman list.
    class List < ApplicationRecord
      include Wisper.model

      # Settings for a new list. List owners can change these in Postorius afterward.
      DEFAULT_SETTINGS = {
        archive_policy: "private",

        # "defer" means default processing
        default_member_action: "defer",

        # What to do with mail from nonmembers (i.e. outsiders). We default this to 'hold' (send to
        # moderators) but currently don't enforce it because for smaller lists, e.g.
        # committee lists, this is a pain. We could perhaps add every person in the community as
        # a permitted sender, but this would have performance issues. If we start seeing spam
        # flowing as a result of this we may have to enforce.
        default_nonmember_action: "hold",

        # Disabling welcome messages for now because they are gross looking and probably not necessary
        # and they tend to be problematic when first migrating lists into the system.
        send_welcome_message: false
      }.freeze

      # Settings reset on every sync, including the nightly EnforceListConfigJob, so a change made in
      # Postorius doesn't last. Some prevent trouble (spam, backscatter, bounces). The rest are Mailman
      # features that no active list uses and that Gather's own lists won't support, so we keep anyone
      # from starting to depend on them.
      ENFORCED_SETTINGS = {
        # Lists aren't shown in Postorius's public index.
        advertised: false,

        # Max size in kilobytes, so this is 10 MiB. For fair use of storage and to control costs.
        max_message_size: 10 * 1_024,

        # People shouldn't be subscribing to lists directly as their subscription won't be sync'd back
        # to Gather. Also, lists aren't advertised so this should be rare.
        # So at least this way the moderators will be able to tell them not to do that.
        subscription_policy: "moderate",

        # Our subject prefix and footer break the poster's DKIM signature even when their domain's DMARC
        # policy is relaxed, so we rewrite From on every post, not just ones from p=reject domains.
        dmarc_mitigate_action: "munge_from",
        dmarc_mitigate_unconditionally: true,

        # The "your post is held" reply, autoresponses and goodbye messages all go to the From address.
        # On spam that address is forged, so the replies are backscatter. Goodbye messages would also
        # go out in bursts when Gather removes members in bulk during a sync.
        respond_to_post_requests: false,
        autorespond_owner: "none",
        autorespond_postings: "none",
        autorespond_requests: "none",
        send_goodbye_message: false,

        # These hold ordinary posts (widely cc'd, mentioning "unsubscribe", sent by Bcc or via an alias)
        # and annoy moderators. We rely on spam filtering and the sender rules instead.
        max_num_recipients: 0, # 0 means no limit
        administrivia: false,
        require_explicit_destination: false,

        # Held posts can be spam, so don't send their attachments to moderators. This setting comes from
        # our patch to Mailman.
        admin_notify_held_with_attachment: false,

        # Not used and won't be supported.
        anonymous_list: false,
        personalize: "none",
        gateway_to_mail: false,
        gateway_to_news: false,
        filter_content: false,
        convert_html_to_plaintext: false,
        preferred_language: "en",
        reply_goes_to_list: "no_munging"
      }.freeze

      # Values replaced on every sync, with other values left alone. Each is setting => {from => to}.
      ENFORCED_REPLACEMENTS = {
        # Public archives won't be supported. Lists with no archive keep having none.
        archive_policy: {"public" => "private"},

        # Members' posts should never bounce back. Holding them (announcement lists) is fine.
        default_member_action: {"reject" => "defer"}
      }.freeze

      acts_as_tenant :cluster

      attr_accessor :config

      belongs_to :domain
      belongs_to :group, inverse_of: :mailman_list

      normalize_attributes :name

      after_save { group.__elasticsearch__.index_document }

      # Mailman's listname_chars setting defaults to [-_.0-9a-z]. Not keen to mess with it.
      validates :name, format: {with: /\A[-_.a-z0-9]+\z/}
      validates :name, uniqueness: {scope: :domain_id}
      validates :domain_id, presence: true

      delegate :name, to: :domain, prefix: true
      delegate :communities, to: :group
      delegate :name, to: :group, prefix: true

      def fqdn_listname
        "#{name}@#{domain_name}"
      end

      def list_memberships
        regular = owner_moderator_memberships + normal_memberships
        regular + community_sender_memberships(regular)
      end

      def syncable?
        group&.active?
      end

      def remote_id?
        remote_id.present?
      end

      def list_memberships_for_group_membership_and_mm_user(mship, mm_user)
        roles = ["member"]
        if mship.manager?
          roles << "owner" if managers_can_administer?
          roles << "moderator" if managers_can_moderate?
        end
        roles.map do |role|
          ListMembership.new(
            mailman_user: mm_user,
            list_id: remote_id,
            role: role,
            # Mailman automatically sets owners & moderators to "accept", so we match that here
            # to avoid spurious diff mismatches during sync.
            moderation_action: %w[owner moderator].include?(role) ? "accept" : nil
          )
        end
      end

      def default_config
        DEFAULT_SETTINGS.merge(ENFORCED_SETTINGS).merge(
          display_name: group_name,
          subject_prefix: "[#{name}] "
        )
      end

      # The settings to send to an existing list, given its current config from the Mailman API.
      def enforced_config(current_config)
        replacements = ENFORCED_REPLACEMENTS.filter_map do |setting, map|
          new_value = map[current_config[setting.to_s]]
          [setting, new_value] if new_value
        end
        ENFORCED_SETTINGS.merge(replacements.to_h)
      end

      private

      def owner_moderator_memberships
        # Groups that can administer this group must have at least the same communities if not more.
        ability_groups = Group.active.in_communities(group.communities)
        %i[administer moderate].flat_map do |ability|
          role = (ability == :administer) ? "owner" : "moderator"
          ability_groups.where("can_#{ability}_email_lists": true).flat_map do |ability_group|
            ability_group.members.map do |member|
              mm_user = find_or_initialize_mm_user_for(member)
              # Mailman automatically sets owners & moderators to "accept", so we match that here
              # to avoid spurious diff mismatches during sync.
              ListMembership.new(mailman_user: mm_user, list_id: remote_id, role: role,
                moderation_action: "accept")
            end
          end
        end
      end

      def normal_memberships
        group.computed_memberships(user_eager_load: :group_mailman_user).flat_map do |mship|
          next if mship.opt_out?
          mm_user = find_or_initialize_mm_user_for(mship.user)
          list_memberships_for_group_membership_and_mm_user(mship, mm_user)
        end.compact
      end

      # Returns nonmember ListMemberships (with moderation_action: "accept") for all active community
      # members who are not already in the regular membership list. These allow community members to
      # send to the list without receiving from it.
      def community_sender_memberships(regular_mships)
        return [] unless all_cmty_members_can_send?
        regular_emails = regular_mships.map(&:email).to_set
        ::User.active.real.in_community(communities).reject { |u| regular_emails.include?(u.email) }.map do |user|
          mm_user = find_or_initialize_mm_user_for(user)
          ListMembership.new(mailman_user: mm_user, list_id: remote_id,
            role: "nonmember", moderation_action: "accept")
        end
      end

      # Keeps a local hash to prevent initializing multiple Mailman::User objs for the same user.
      def find_or_initialize_mm_user_for(user)
        @mm_users_by_user ||= {}
        return @mm_users_by_user[user] if @mm_users_by_user.key?(user)
        @mm_users_by_user[user] = Mailman::User.find_or_initialize_by(user: user)
      end
    end
  end
end
