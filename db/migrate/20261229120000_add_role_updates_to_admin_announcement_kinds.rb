# frozen_string_literal: true

class AddRoleUpdatesToAdminAnnouncementKinds < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint(:admin_announcements, "kind IN ('functionality', 'legal')",
      name: "admin_announcements_kind_enum")
    add_check_constraint(:admin_announcements, "kind IN ('functionality', 'legal', 'role_updates')",
      name: "admin_announcements_kind_enum")
    # A role update's email names the roles the person holds, so it must go to chosen roles.
    add_check_constraint(:admin_announcements,
      "kind <> 'role_updates' OR NOT ('all_users' = ANY(recipient_roles))",
      name: "admin_announcements_role_updates_roles")
  end

  def down
    remove_check_constraint(:admin_announcements,
      "kind <> 'role_updates' OR NOT ('all_users' = ANY(recipient_roles))",
      name: "admin_announcements_role_updates_roles")
    remove_check_constraint(:admin_announcements, "kind IN ('functionality', 'legal', 'role_updates')",
      name: "admin_announcements_kind_enum")
    add_check_constraint(:admin_announcements, "kind IN ('functionality', 'legal')",
      name: "admin_announcements_kind_enum")
  end
end
