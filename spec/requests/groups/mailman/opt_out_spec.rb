# frozen_string_literal: true

require "rails_helper"

# The browser flow is in spec/system/groups/group_spec.rb. These are the cases a browser doesn't reach
# by clicking: repeated requests and requests from people who aren't in the group.
describe "email list opt-out" do
  let(:group) { create(:group, availability: "closed") }
  let!(:list) { create(:group_mailman_list, group: group) }
  let(:actor) { create(:user) }

  before do
    use_user_subdomain(actor)
    sign_in(actor)
  end

  context "as a group member" do
    before { create(:group_membership, group: group, user: actor, kind: "joiner") }

    it "opts out once even if asked twice, and opts back in" do
      2.times do
        put("/groups/mailman/lists/#{list.id}/opt_out")
        expect(response).to redirect_to("/groups/#{group.id}")
      end
      expect(list.opt_outs.where(user: actor).count).to eq(1)

      2.times do
        put("/groups/mailman/lists/#{list.id}/opt_in")
        expect(response).to redirect_to("/groups/#{group.id}")
      end
      expect(list.opt_outs.where(user: actor).count).to eq(0)
    end
  end

  context "as someone not in the group" do
    it "doesn't allow opting out" do
      expect { put("/groups/mailman/lists/#{list.id}/opt_out") }.to raise_error(Pundit::NotAuthorizedError)
      expect(list.opt_outs.count).to eq(0)
    end
  end
end
