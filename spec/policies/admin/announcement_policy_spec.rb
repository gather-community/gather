# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementPolicy do
  describe "permissions" do
    include_context "policy permissions"

    let(:draft) { build(:admin_announcement, status: :draft) }

    permissions :index?, :show?, :create? do
      it "permits super admins only" do
        expect(subject).to permit(super_admin, Admin::Announcement)
        expect(subject).not_to permit(cluster_admin, Admin::Announcement)
        expect(subject).not_to permit(admin, Admin::Announcement)
        expect(subject).not_to permit(user, Admin::Announcement)
      end
    end

    permissions :update?, :preview?, :deliver? do
      it "permits super admins, for drafts only" do
        expect(subject).to permit(super_admin, draft)
        expect(subject).not_to permit(cluster_admin, draft)
        %i[pending sent error].each do |status|
          expect(subject).not_to permit(super_admin, build(:admin_announcement, status: status))
        end
      end
    end
  end

  describe "permitted_attributes" do
    let(:actor) { create(:super_admin) }

    it "allows test mode only when creating" do
      new_attributes = described_class.new(actor, Admin::Announcement).permitted_attributes
      expect(new_attributes).to eq([:subject, :body, :kind, :test_mode, {recipient_roles: []}])
      draft_attributes = described_class.new(actor, create(:admin_announcement)).permitted_attributes
      expect(draft_attributes).to eq([:subject, :body, :kind, {recipient_roles: []}])
    end
  end

  describe "scope" do
    let!(:announcement) { create(:admin_announcement) }

    it "returns all announcements for super admins and none for others" do
      expect(described_class::Scope.new(create(:super_admin),
        Admin::Announcement.all).resolve).to eq([announcement])
      expect(described_class::Scope.new(create(:admin), Admin::Announcement.all).resolve).to be_empty
    end
  end
end
