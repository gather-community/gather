# frozen_string_literal: true

require "rails_helper"

describe Groups::Mailman::ListPolicy do
  describe "permissions" do
    include_context "policy permissions"
    let(:communities) { [community, communityC] }
    let(:group) { create(:group, availability: "open", communities: communities) }
    let(:manager) { create(:group_membership, group: group, kind: "manager").user }
    let(:list) { build(:group_mailman_list, group: group) }
    let(:record) { list }

    shared_examples_for "permits active admins in group's communities but not regular users" do
      it do
        expect(subject).to permit(admin, list)
        expect(subject).not_to permit(admin_cmtyB, list)
        expect(subject).not_to permit(inactive_admin, list)
        expect(subject).to permit(cluster_admin_cmtyB, list)
        expect(subject).to permit(super_admin_cmtyX, list)
        expect(subject).not_to permit(user, list)
        expect(subject).not_to permit(user_cmtyC, list)
      end
    end

    permissions :new?, :edit?, :destroy? do
      it_behaves_like "permits active admins in group's communities but not regular users"
      it { is_expected.not_to permit(manager, list) }
    end

    permissions :edit_name? do
      it_behaves_like "permits active admins in group's communities but not regular users"
      it { is_expected.not_to permit(manager, list) }

      context "when list is not new record" do
        before { list.save! }
        it { is_expected.not_to permit(admin, list) }
      end
    end

    permissions :sync? do
      it "permits any user who can view the list" do
        expect(subject).to permit(user, list)
        expect(subject).to permit(user_cmtyC, list)
        expect(subject).to permit(user_cmtyB, list)
      end
    end

    describe "opting out and back in" do
      let(:joiner) { create(:group_membership, group: group, kind: "joiner").user }
      let(:opted_out_joiner) do
        create(:group_membership, group: group, kind: "joiner").user.tap do |u|
          create(:group_mailman_opt_out, list: list, user: u)
        end
      end
      let(:list) { create(:group_mailman_list, group: group) }

      permissions :opt_out? do
        it "permits members who haven't opted out" do
          expect(subject).to permit(joiner, list)
          expect(subject).to permit(manager, list)
          expect(subject).not_to permit(opted_out_joiner, list)
          expect(subject).not_to permit(user, list)
          expect(subject).not_to permit(admin, list)
        end

        context "with unsaved list" do
          let(:list) { build(:group_mailman_list, group: group) }
          it { is_expected.not_to permit(manager, list) }
        end

        context "with inactive group" do
          let(:group) { create(:group, :inactive, availability: "open", communities: communities) }
          it { is_expected.not_to permit(joiner, list) }
        end

        context "with everybody group" do
          let(:group) { create(:group, availability: "everybody", communities: [community]) }

          it "permits full-access users in the group's communities" do
            expect(subject).to permit(user, list)
            expect(subject).not_to permit(user_cmtyB, list)
            expect(subject).not_to permit(inactive_user, list)
            expect(subject).not_to permit(child, list)
          end
        end
      end

      permissions :opt_in? do
        it "permits only people who have opted out" do
          expect(subject).to permit(opted_out_joiner, list)
          expect(subject).not_to permit(joiner, list)
          expect(subject).not_to permit(user, list)
        end
      end
    end
  end
end
