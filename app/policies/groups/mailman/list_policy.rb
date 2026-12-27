# frozen_string_literal: true

module Groups
  module Mailman
    class ListPolicy < ApplicationPolicy
      alias_method :list, :record

      def new?
        active? && list.group && group_policy.appropriate_admin?
      end

      def edit?
        new?
      end

      def edit_name?
        edit? && list.new_record?
      end

      def show?
        list.group && group_policy.show?
      end

      def sync?
        show?
      end

      def destroy?
        new?
      end

      # Any member of the group can stop getting the list's mail. They stay in the group.
      def opt_out?
        active? && list.persisted? && group_member? && !list.opted_out?(user)
      end

      def opt_in?
        active? && list.persisted? && group_member? && list.opted_out?(user)
      end

      private

      def group_member?
        group = list.group
        return false if group.nil? || group.inactive?
        if group.everybody?
          user.full_access? && record_tied_to_user_community?
        else
          !group.membership_for(user).nil?
        end
      end

      def group_policy
        @group_policy ||= GroupPolicy.new(user, list.group)
      end
    end
  end
end
