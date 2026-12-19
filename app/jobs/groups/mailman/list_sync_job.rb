# frozen_string_literal: true

module Groups
  module Mailman
    # Synchronizes Gather lists to Mailman lists, including list memberships unless
    # sync_memberships is false (as in the nightly EnforceListConfigJob).
    class ListSyncJob < SyncJob
      attr_accessor :list

      def perform(list_id: nil, list_attribs: nil, destroyed: false, sync_memberships: true)
        # If the list was destroyed, build a temporary one with the passed attributes.
        # Otherwise, load the persisted one.
        params = {klass: Mailman::List}.merge(destroyed ? {attribs: list_attribs} : {id: list_id})
        with_object_in_cluster_context(**params) do |list|
          if destroyed || !list.syncable?
            api.delete_list(list) if list.remote_id?
            return
          end
          api.create_domain(list.domain)
          create_or_update_list(list)
          raise ArgumentError, "list remote_id is missing for #{list.fqdn_listname}" if list.remote_id.nil?
          api.configure_list(list)
          MembershipSyncJob.perform_later("Groups::Mailman::List", list.id) if sync_memberships
        end
      end

      private

      def create_or_update_list(list)
        # Create will return nil if the list already exists.
        # If we get a non-nil return here, we know the create was successful.
        if (remote_id = api.create_list(list))
          list.update!(remote_id: remote_id)

          # `config` is an ephemeral attribute just used for passing things to the api adapter.
          # Since we just created this list, we send our full default set.
          list.config = list.default_config
        # Otherwise, the list must already exist, so we just send the settings we enforce. Some of those
        # depend on the list's current values, so we fetch them first.
        else
          list.config = list.enforced_config(api.list_config(list))
        end
      end
    end
  end
end
