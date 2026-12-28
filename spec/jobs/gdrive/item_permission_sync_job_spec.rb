# frozen_string_literal: true

require "rails_helper"

describe GDrive::ItemPermissionSyncJob do
  include_context "jobs"

  # Had to set up real permissions on Google side to get the cassette built.
  # This was a pain. I changed the email addresses after the fact so that
  # they are not published publicly. The IDs are not sensitive.
  # So this test is pretty hard to work with if you want to re-record the cassette.
  # For small changes, one could just copy the requests in the cassette
  # (there are examples of posts, patches, and deletes) and replace the IDs.
  #
  # Here is how I got the list of existing permissions with their IDs so
  # that I could fill them in below.
  #
  # config = GDrive::Config.find_by(community_id: community_id)
  # wrapper = GDrive::Wrapper.new(config: config, google_user_id: "drxxxin@example.net")
  # wrapper.list_permissions("0AGH_tsBj1z-0Uk9PVA", fields: "permissions(id,emailAddress,role)",
  #   supports_all_drives: true)

  let!(:config) { create(:gdrive_config, org_user_id: "drxxxin@example.net") }
  let!(:token) { create(:gdrive_token, gdrive_config: config, google_user_id: "drxxxin@example.net") }
  let!(:user1) { create(:user, google_email: "tsxxxch@gmail.com") }
  let!(:user2) { create(:user, google_email: "toxxxth@gmail.com") }
  let!(:user3) { create(:user, google_email: "nixxxen@gmail.com") }
  let!(:user4) { create(:user, google_email: "wyxxxnd@gmail.com") }
  let!(:user5) { create(:user, google_email: "rhxxxnd@gmail.com") }
  let!(:user6) { create(:user, google_email: "foo6@example.com") }
  let!(:user7) { create(:user, google_email: "toxxxne@gmail.com") }
  let!(:user8) { create(:user, google_email: nil) }
  let!(:group1) { create(:group, joiners: [user1, user8]) }
  let!(:group2) { create(:group, joiners: [user2]) }
  # Everybody but user1, user6 and user7.
  let!(:group3) { create(:group, joiners: [user2, user3, user4, user5, user8]) }
  let!(:group4) { create(:group, joiners: [user4, user5]) }
  let!(:group5) { create(:group, joiners: [user5]) }
  let!(:group6) { create(:group, :inactive, joiners: [user5]) }
  let!(:decoy) { create(:group, joiners: [user6]) }
  let!(:item) { create(:gdrive_item, gdrive_config: config, external_id: "0AGH_tsBj1z-0Uk9PVA") }

  # There is no SyncedPermission for this ItemGroup, and user1 isn't in group3,
  # so the permission should be created.
  let!(:item_grp1) { create(:gdrive_item_group, item: item, group: group1, access_level: "fileOrganizer") }

  # user2 has a SyncedPermission but the ItemGroup has gone away so their access should be downgraded to
  # reader, since they still have that permission via group3.

  # This ItemGroup has existing SyncedPermissions for multiple users b/c group3 has most of them.
  # But user3's google_email has changed so this should be updated with Google.
  let!(:item_grp3) { create(:gdrive_item_group, item: item, group: group3, access_level: "reader") }

  # There is no SyncedPermission for this ItemGroup, so user4's access should be upgraded to writer,
  # but user5's access is already fileOrganizer so that should not be altered.
  let!(:item_grp4) { create(:gdrive_item_group, item: item, group: group4, access_level: "writer") }

  # There is a SyncedPermission for this ItemGroup so user5 should keep fileOrganizer access.
  let!(:item_grp5) { create(:gdrive_item_group, item: item, group: group5, access_level: "fileOrganizer") }

  # This ItemGroup's Group is disabled so it should be ignored, and user6 isn't
  # in group3, so no permission should get created for user6.
  let!(:item_grp6) { create(:gdrive_item_group, item: item, group: group6, access_level: "fileOrganizer") }

  # There is no item_grp7 and user7 isn't in group3, so synced_permission5 should get destroyed.

  # These are the permissions we are assuming are already present with Google.
  # We include their IDs so that the sync operation will run properly.
  let!(:synced_permission1) do
    # from deleted ItemGroup
    create_synced_permission(user2, "12363746022515177322", "writer")
  end
  let!(:synced_permission2) do
    # from item_grp3
    create_synced_permission(user3, "13716252126343845941", "reader", "jpxxxnd@gmail.com")
  end
  let!(:synced_permission3) do
    # from item_grp3
    create_synced_permission(user4, "04222176880777586303", "reader")
  end
  let!(:synced_permission4) do
    # from item_grp5
    create_synced_permission(user5, "04128002020459748401", "fileOrganizer")
  end
  let!(:synced_permission5) do
    # from deleted ItemGroup
    create_synced_permission(user7, "02022397847969109002", "reader")
  end

  subject(:job) do
    described_class.new(cluster_id: Defaults.cluster.id, community_id: Defaults.community.id,
      item_id: item.id)
  end

  context "with valid item" do
    it "adds new permissions, updates permissions correctly, removes obsolete permissions" do
      VCR.use_cassette("gdrive/item_permission_sync_job/happy_path") do
        perform_job
      end
      attribs_to_check = %i[user_id google_email access_level]
      synced_permissions = GDrive::SyncedPermission.all
      sp_attribs = synced_permissions.map { |sp| sp.attributes.symbolize_keys.slice(*attribs_to_check) }
      expect(sp_attribs).to contain_exactly(
        {user_id: user1.id, google_email: "tsxxxch@gmail.com", access_level: "fileOrganizer"},
        {user_id: user2.id, google_email: "toxxxth@gmail.com", access_level: "reader"},
        {user_id: user3.id, google_email: "nixxxen@gmail.com", access_level: "reader"},
        {user_id: user4.id, google_email: "wyxxxnd@gmail.com", access_level: "writer"},
        {user_id: user5.id, google_email: "rhxxxnd@gmail.com", access_level: "fileOrganizer"}
      )
      expect(GDrive::SyncedPermission.all.map { |sp| [sp.item_id, sp.item_external_id] }.uniq)
        .to eq([[item.id, "0AGH_tsBj1z-0Uk9PVA"]])
    end
  end

  # These three scenarios use a separate item so only the three permissions below are in scope
  # for the job, keeping the test isolated from the main happy_path setup.
  context "with inherited_access_level" do
    let!(:inherited_item) do
      create(:gdrive_item, gdrive_config: config, external_id: "0AGH_tsBj1z-INHERITED0001")
    end

    # Scenario 1: inherited_access_level non-nil, no applicable ItemGroup (direct level nil).
    # access_level resets to inherited "reader" from "writer" in DB. No group grants access,
    # so it stays at "reader" and is downgraded via PATCH.
    let!(:user_a) { create(:user, google_email: "aaa_inherited@example.com") }
    let!(:perm_a) do
      create(:gdrive_synced_permission, user: user_a, item: inherited_item,
        access_level: "writer", inherited_access_level: "reader", external_id: "10000000000000000001")
    end

    # Scenario 2: inherited_access_level non-nil, direct level equals inherited.
    # access_level resets to "reader" (inherited). Group also grants "reader", so no upgrade.
    # DB already has "reader", so no API call.
    let!(:user_b) { create(:user, google_email: "bbb_inherited@example.com") }
    let!(:group_for_b) { create(:group, joiners: [user_b]) }
    let!(:item_grp_for_b) do
      create(:gdrive_item_group, item: inherited_item, group: group_for_b, access_level: "reader")
    end
    let!(:perm_b) do
      create(:gdrive_synced_permission, user: user_b, item: inherited_item,
        access_level: "reader", inherited_access_level: "reader", external_id: "10000000000000000002")
    end

    # Scenario 3: inherited_access_level non-nil, direct level higher than inherited.
    # access_level resets to "reader" (inherited), then group grants "writer" (higher), so it
    # upgrades to "writer" via PATCH.
    let!(:user_c) { create(:user, google_email: "ccc_inherited@example.com") }
    let!(:group_for_c) { create(:group, joiners: [user_c]) }
    let!(:item_grp_for_c) do
      create(:gdrive_item_group, item: inherited_item, group: group_for_c, access_level: "writer")
    end
    let!(:perm_c) do
      create(:gdrive_synced_permission, user: user_c, item: inherited_item,
        access_level: "reader", inherited_access_level: "reader", external_id: "10000000000000000003")
    end

    subject(:job) do
      described_class.new(cluster_id: Defaults.cluster.id, community_id: Defaults.community.id,
        item_id: inherited_item.id)
    end

    it "uses inherited_access_level as a floor when no direct access is higher" do
      VCR.use_cassette("gdrive/item_permission_sync_job/inherited_access_level") do
        perform_job
      end
      attribs_to_check = %i[user_id google_email access_level]
      synced_permissions = GDrive::SyncedPermission.where(item_id: inherited_item.id)
      sp_attribs = synced_permissions.map { |sp| sp.attributes.symbolize_keys.slice(*attribs_to_check) }
      expect(sp_attribs).to contain_exactly(
        # No direct access; falls back to inherited "reader", downgraded from "writer" in DB
        {user_id: user_a.id, google_email: "aaa_inherited@example.com", access_level: "reader"},
        # Direct level equals inherited; stays at "reader"
        {user_id: user_b.id, google_email: "bbb_inherited@example.com", access_level: "reader"},
        # Direct level "writer" exceeds inherited "reader"; upgrades to "writer"
        {user_id: user_c.id, google_email: "ccc_inherited@example.com", access_level: "writer"}
      )
    end
  end

  context "with roles Gather doesn't manage" do
    let!(:managed_item) do
      create(:gdrive_item, gdrive_config: config, external_id: "0AGH_tsBj1z-UNMANAGED001")
    end

    # Inherited Manager with a stale "writer" in the DB and no group: must not be downgraded or removed.
    let!(:user_d) { create(:user, google_email: "ddd_unmanaged@example.com") }
    let!(:perm_d) do
      create(:gdrive_synced_permission, user: user_d, item: managed_item,
        access_level: "writer", inherited_access_level: "organizer", external_id: "20000000000000000001")
    end

    # Direct owner who is in a group granting "writer": must not be downgraded.
    let!(:user_e) { create(:user, google_email: "eee_unmanaged@example.com") }
    let!(:group_for_e) { create(:group, joiners: [user_e]) }
    let!(:item_grp_for_e) do
      create(:gdrive_item_group, item: managed_item, group: group_for_e, access_level: "writer")
    end
    let!(:perm_e) do
      create(:gdrive_synced_permission, user: user_e, item: managed_item,
        access_level: "owner", inherited_access_level: "owner", external_id: "20000000000000000002")
    end

    subject(:job) do
      described_class.new(cluster_id: Defaults.cluster.id, community_id: Defaults.community.id,
        item_id: managed_item.id)
    end

    it "makes no API calls and keeps the unmanaged levels" do
      # No cassette interactions, so any API call would fail.
      VCR.use_cassette("gdrive/item_permission_sync_job/unmanaged_no_requests", record: :none) do
        perform_job
      end
      expect(perm_d.reload.access_level).to eq("organizer")
      expect(perm_e.reload.access_level).to eq("owner")
    end
  end

  # Unsubscribing from an everybody group's email list used to be opting out of the group itself, which
  # also took away the Drive access the group gave. Now it only stops the list's email.
  context "with someone who unsubscribed from an everybody group's email list" do
    # The group is in its own community so its only member is user_f.
    let!(:other_community) { create(:community) }
    let!(:user_f) { create(:user, community: other_community, google_email: "fff_unsubscribed@example.com") }
    let!(:everybody_group) { create(:group, availability: "everybody", communities: [other_community]) }
    let!(:list) { create(:group_mailman_list, group: everybody_group) }
    let!(:opt_out) { create(:group_mailman_opt_out, list: list, user: user_f) }
    let!(:unsubscribed_item) do
      create(:gdrive_item, gdrive_config: config, external_id: "0AGH_tsBj1z-UNSUBSCRIBED1")
    end
    let!(:item_grp_everybody) do
      create(:gdrive_item_group, item: unsubscribed_item, group: everybody_group, access_level: "reader")
    end
    let!(:perm_f) do
      create(:gdrive_synced_permission, user: user_f, item: unsubscribed_item,
        access_level: "reader", external_id: "20000000000000000003")
    end

    subject(:job) do
      described_class.new(cluster_id: Defaults.cluster.id, community_id: Defaults.community.id,
        item_id: unsubscribed_item.id)
    end

    it "keeps their Drive access" do
      expect(everybody_group.members).to eq([user_f])
      # No cassette interactions, so removing the permission (or any other API call) would fail.
      VCR.use_cassette("gdrive/item_permission_sync_job/unsubscribed_no_requests", record: :none) do
        perform_job
      end
      expect(perm_f.reload.access_level).to eq("reader")
    end
  end

  context "with refresh that fails" do
    subject(:job) do
      described_class.new(cluster_id: Defaults.cluster.id, community_id: Defaults.community.id,
        item_id: item.id, refresh_synced_permissions: true)
    end

    # Use the production rescue behavior, where the inner job's rescue_from used to swallow the error.
    it "reports the error once and doesn't proceed with the sync" do
      expect_any_instance_of(GDrive::RefreshSyncedPermissionsJob).to receive(:perform)
        .and_raise(ActiveRecord::StatementInvalid)
      expect_any_instance_of(described_class).not_to receive(:handle_item_with_lock)
      expect(Gather::ErrorReporter.instance).to receive(:report).once
      with_env("RESCUE_FROM_JOB_EXCEPTIONS" => "true") { perform_job }
    end
  end

  context "with deleted item" do
    it "removes all permissions" do
      item.destroy

      # The destroy should not delete the synced permissions since they are not
      # linked with a foreign key.
      expect(GDrive::SyncedPermission.all).not_to be_empty

      VCR.use_cassette("gdrive/item_permission_sync_job/deleted_item") do
        perform_job
      end
      expect(GDrive::SyncedPermission.all).to be_empty
    end
  end

  def create_synced_permission(user, external_id, level, google_email = user.google_email, **kwargs)
    create(:gdrive_synced_permission, user: user, item: item, google_email: google_email,
      access_level: level, external_id: external_id, **kwargs)
  end
end
