# frozen_string_literal: true

module Admin
  # Governs announcements to all admins (see Announcement). Only super admins may write or send them.
  # Once sent (or sending), an announcement can't be changed.
  class AnnouncementPolicy < ApplicationPolicy
    class Scope < Scope
      def resolve
        active_super_admin? ? scope : scope.none
      end
    end

    def index?
      active_super_admin?
    end

    def show?
      active_super_admin?
    end

    def create?
      active_super_admin?
    end

    def update?
      active_super_admin? && draft?
    end

    def preview?
      update?
    end

    def deliver?
      update?
    end

    # Test mode is chosen when the draft is created; it can't be switched on or off after previewing.
    def permitted_attributes
      attrs = %i[subject body kind]
      attrs << :test_mode unless record.is_a?(Announcement) && record.persisted?
      attrs << {recipient_roles: []}
    end

    private

    def draft?
      record.is_a?(Announcement) && record.draft?
    end

    def allow_class_based_auth?
      true
    end
  end
end
