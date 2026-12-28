# frozen_string_literal: true

require "rails_helper"

describe Notifications::PreferencesForm do
  let(:user) { create(:user) }
  let(:group) { create(:group, joiners: [user]) }
  let!(:list) { create(:group_mailman_list, group: group) }
  let(:other_list) { create(:group_mailman_list) }
  let(:form) { described_class.new(user: user, policy: UserPolicy.new(user, user)) }

  def update(lists)
    form.update(ActionController::Parameters.new(lists: lists))
  end

  it "lists the groups whose list the user is on" do
    other_list
    expect(form.groups_with_lists).to eq([group])
  end

  it "unsubscribes and resubscribes" do
    update(list.id.to_s => "0")
    expect(list.opted_out?(user)).to be(true)
    expect(form.subscribed_to?(list)).to be(false)

    update(list.id.to_s => "1")
    expect(list.opted_out?(user)).to be(false)
  end

  it "queues a list membership sync for each change" do
    list.update!(remote_id: "foo.example.com")
    expect { update(list.id.to_s => "0") }
      .to have_enqueued_job(Groups::Mailman::MembershipSyncJob).with("Groups::Mailman::List", list.id)
    expect { update(list.id.to_s => "1") }
      .to have_enqueued_job(Groups::Mailman::MembershipSyncJob).with("Groups::Mailman::List", list.id)
  end

  it "doesn't touch a list whose box didn't change" do
    create(:group_mailman_opt_out, list: list, user: user)
    expect { update(list.id.to_s => "0") }.not_to change { Groups::Mailman::OptOut.pluck(:id) }
    expect { update({}) }.not_to change { Groups::Mailman::OptOut.count }
  end

  it "ignores a list the user isn't on" do
    expect { update(other_list.id.to_s => "0") }.not_to change { Groups::Mailman::OptOut.count }
  end
end
