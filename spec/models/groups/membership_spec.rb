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
require "rails_helper"

describe Groups::Membership do
  it "has a valid factory" do
    create(:group_membership)
  end

  describe "destroying" do
    let(:group) { create(:group) }
    let(:list) { create(:group_mailman_list, group: group) }
    let(:membership) { create(:group_membership, group: group, kind: "joiner") }
    let!(:opt_out) { create(:group_mailman_opt_out, list: list, user: membership.user) }
    let!(:other_opt_out) { create(:group_mailman_opt_out, list: list) }

    it "clears the person's opt-out from the group's list, so they get its mail if they rejoin" do
      membership.destroy
      expect(Groups::Mailman::OptOut.exists?(opt_out.id)).to be(false)
      expect(Groups::Mailman::OptOut.exists?(other_opt_out.id)).to be(true)
    end

    context "for a manager of an everybody group" do
      let(:group) { create(:group, availability: "everybody") }
      let(:membership) { create(:group_membership, group: group, kind: "manager") }

      it "keeps their opt-out, since they're still in the group" do
        membership.destroy
        expect(Groups::Mailman::OptOut.exists?(opt_out.id)).to be(true)
      end
    end
  end

  it "can't be an opt-out" do
    expect { create(:group_membership, kind: "opt_out") }.to raise_error(ActiveRecord::StatementInvalid)
  end
end
