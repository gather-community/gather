# frozen_string_literal: true

# == Schema Information
#
# Table name: group_memberships
#
#  id         :bigint           not null, primary key
#  cluster_id :bigint           not null
#  created_at :datetime         not null
#  group_id   :bigint           not null
#  kind       :string(32)       default("joiner"), not null
#  updated_at :datetime         not null
#  user_id    :bigint           not null
#
module Groups
  # Joins a user to a group.
  class Membership < ApplicationRecord
    include Wisper.model

    KINDS = %i[manager joiner].freeze

    acts_as_tenant :cluster

    belongs_to :group, inverse_of: :memberships
    belongs_to :user, class_name: "::User"

    scope :managers, -> { where(kind: "manager") }
    scope :joiners, -> { where(kind: "joiner") }
    scope :including_users_and_communities, -> { includes(:user).merge(::User.including_communities) }
    scope :by_kind_and_user_name, lambda {
      whens = KINDS.each_with_index.map { |k, i| "WHEN '#{k}' THEN #{i}" }.join(" ")
      joins(:user).order(Arel.sql("CASE kind #{whens} END")).merge(::User.by_name)
    }

    normalize_attributes :kind

    validates :user_id, presence: true
    validates :kind, presence: true
    validate :from_affiliated_community

    # Someone who leaves a group gets its list's mail again if they rejoin. Not for 'everybody' groups:
    # there the only rows are managers, and someone who stops being a manager is still in the group.
    after_destroy :destroy_list_opt_out

    delegate :name, to: :group, prefix: true

    def joiner?
      kind == "joiner"
    end

    def manager?
      kind == "manager"
    end

    private

    def destroy_list_opt_out
      return if group.everybody?
      group.mailman_list&.opt_outs&.where(user_id: user_id)&.destroy_all
    end

    def from_affiliated_community
      return if group.communities.empty?
      errors.add(:user_id, :unaffiliated) unless group.communities.include?(user&.community)
    end
  end
end
