# frozen_string_literal: true

require "rails_helper"

describe Groups::Mailman::EnforceListConfigJob do
  include_context "jobs"

  let(:other_cluster) { create(:cluster) }
  let!(:list) { create(:group_mailman_list, remote_id: "foo.tscoho.org") }
  let!(:not_yet_created) { create(:group_mailman_list, remote_id: nil) }
  let!(:inactive) do
    create(:group_mailman_list, remote_id: "bar.tscoho.org").tap { |l| l.group.deactivate }
  end
  let!(:other_cluster_list) do
    ActsAsTenant.with_tenant(other_cluster) do
      create(:group_mailman_list, remote_id: "baz.other.org",
        group: create(:group, communities: [create(:community)]))
    end
  end

  it "enqueues a config-only sync for each active list that exists in Mailman, in every cluster" do
    expect { perform_job }.to have_enqueued_job(Groups::Mailman::ListSyncJob).exactly(2).times
    expect(Groups::Mailman::ListSyncJob).to have_been_enqueued
      .with(list_id: list.id, sync_memberships: false)
    expect(Groups::Mailman::ListSyncJob).to have_been_enqueued
      .with(list_id: other_cluster_list.id, sync_memberships: false)
  end
end
