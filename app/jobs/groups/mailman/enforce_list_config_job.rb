# frozen_string_literal: true

module Groups
  module Mailman
    # Runs nightly. Resets the settings Gather enforces (List::ENFORCED_SETTINGS) on every active list.
    #
    # A list is otherwise only synced when its group or list is saved in Gather, so a setting changed in
    # Postorius would stay changed until someone next edited the group.
    #
    # It enqueues one ListSyncJob per list so each gets the usual retries and a failure on one list
    # doesn't stop the rest. Memberships aren't synced; they have their own triggers.
    class EnforceListConfigJob < ApplicationJob
      queue_as :mailman_sync

      def perform
        lists = ActsAsTenant.without_tenant do
          List.joins(:group).merge(Groups::Group.active).where.not(remote_id: nil).order(:id).to_a
        end
        lists.each do |list|
          ListSyncJob.perform_later(list_id: list.id, sync_memberships: false)
        end
      end
    end
  end
end
