# frozen_string_literal: true

# Opting out used to be a kind of group membership, which only "everybody" groups allowed. It took the
# person out of the group altogether: no list mail, but also no Drive access or calendar permissions
# through the group. Now everybody stays in an "everybody" group, and opting out applies only to the
# group's email list. Any group's members can opt out of its list.
#
# Opt-outs on groups with a list become list opt-outs. Opt-outs on groups without a list are dropped,
# so those people become members again.
class MoveOptOutsToMailmanLists < ActiveRecord::Migration[8.1]
  KIND_CONSTRAINT = "kind IN ('manager', 'joiner')"
  KIND_CONSTRAINT_NAME = "group_memberships_kind_valid"

  def up
    create_table(:group_mailman_opt_outs) do |t|
      t.references(:cluster, null: false, foreign_key: true, index: true)
      t.references(:list, null: false, foreign_key: {to_table: :group_mailman_lists}, index: false)
      t.references(:user, null: false, foreign_key: true, index: true)
      t.timestamps
      t.index(%i[list_id user_id], unique: true)
    end

    execute(<<~SQL.squish)
      INSERT INTO group_mailman_opt_outs (cluster_id, list_id, user_id, created_at, updated_at)
      SELECT m.cluster_id, l.id, m.user_id, m.created_at, NOW()
      FROM group_memberships m INNER JOIN group_mailman_lists l ON l.group_id = m.group_id
      WHERE m.kind = 'opt_out'
      ON CONFLICT DO NOTHING
    SQL

    # These people now get Drive access through the group, but deleting rows in SQL doesn't fire the
    # listeners that sync Drive, so we queue the syncs here. Mailman needs nothing: they still don't
    # get list mail, and the next list sync adds them as permitted senders.
    drive_items = select_rows(<<~SQL.squish)
      SELECT DISTINCT c.cluster_id, c.community_id, i.id
      FROM gdrive_item_groups ig
        INNER JOIN gdrive_items i ON i.id = ig.item_id
        INNER JOIN gdrive_configs c ON c.id = i.gdrive_config_id
      WHERE ig.group_id IN (SELECT group_id FROM group_memberships WHERE kind = 'opt_out')
    SQL

    execute("DELETE FROM group_memberships WHERE kind = 'opt_out'")
    add_check_constraint(:group_memberships, KIND_CONSTRAINT, name: KIND_CONSTRAINT_NAME)

    drive_items.each do |cluster_id, community_id, item_id|
      GDrive::ItemPermissionSyncJob.perform_later(cluster_id: cluster_id, community_id: community_id,
        item_id: item_id, refresh_synced_permissions: true)
    end
  end

  def down
    remove_check_constraint(:group_memberships, KIND_CONSTRAINT, name: KIND_CONSTRAINT_NAME)
    # Only "everybody" groups had opt-out memberships, so list opt-outs on other groups are lost.
    execute(<<~SQL.squish)
      INSERT INTO group_memberships (cluster_id, group_id, user_id, kind, created_at, updated_at)
      SELECT o.cluster_id, l.group_id, o.user_id, 'opt_out', o.created_at, NOW()
      FROM group_mailman_opt_outs o
        INNER JOIN group_mailman_lists l ON l.id = o.list_id
        INNER JOIN groups g ON g.id = l.group_id
      WHERE g.availability = 'everybody'
      ON CONFLICT DO NOTHING
    SQL
    drop_table(:group_mailman_opt_outs)
  end
end
