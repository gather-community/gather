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

      # Good initial settings for a lits.
      DEFAULT_SETTINGS = {
        advertised: false,
        dmarc_mitigate_action: "munge_from",
        archive_policy: "private",

        # Max size in kilobytes, so this is 5 MiB
        max_message_size: 5 * 1_024,

        # People shouldn't be subscribing to lists directly as their subscription won't be sync'd back
        # to Gather. Also, lists won't be advertised so this should be rare.
        # So at least this way the moderators will be able to tell them not to do that.
        subscription_policy: "moderate",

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

      # Settings that will get reset on each sync.
      ENFORCED_SETTINGS = %i[advertised max_message_size subscription_policy].freeze

      acts_as_tenant :cluster

      attr_accessor :config

      belongs_to :domain
      belongs_to :group, inverse_of: :mailman_list
      has_many :opt_outs, class_name: "Groups::Mailman::OptOut", inverse_of: :list, dependent: :destroy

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
        # Loaded once per sync so we don't query for each member. Not kept after, so it can't go stale.
        @opted_out_user_ids_for_sync = opted_out_user_ids.to_set
        regular = owner_moderator_memberships + normal_memberships
        regular + community_sender_memberships(regular)
      ensure
        @opted_out_user_ids_for_sync = nil
      end

      def syncable?
        group&.active?
      end

      def remote_id?
        remote_id.present?
      end

      def opted_out?(user)
        return @opted_out_user_ids_for_sync.include?(user.id) if @opted_out_user_ids_for_sync
        persisted? && opt_outs.exists?(user_id: user.id)
      end

      def opted_out_user_ids
        opt_outs.pluck(:user_id)
      end

      def list_memberships_for_group_membership_and_mm_user(mship, mm_user)
        # A group member who opted out of the list doesn't get its mail but can still send to it,
        # so we make them a nonmember whose posts are accepted. Managers keep their other roles.
        roles = [opted_out?(mship.user) ? "nonmember" : "member"]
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
            moderation_action: (role == "member") ? nil : "accept"
          )
        end
      end

      def default_config
        DEFAULT_SETTINGS.merge(
          display_name: group_name,
          subject_prefix: "[#{name}] ",

          # We will be turning this on for all domains soon. This is a trial.
          dmarc_mitigate_unconditionally: domain_name == "touchstonecohousing.org"
        )
      end

      def enforced_config
        enforced_keys = ENFORCED_SETTINGS.dup
        enforced_keys << :dmarc_mitigate_unconditionally if domain_name == "touchstonecohousing.org"
        default_config.slice(*enforced_keys)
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
          mm_user = find_or_initialize_mm_user_for(mship.user)
          list_memberships_for_group_membership_and_mm_user(mship, mm_user)
        end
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
