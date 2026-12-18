# frozen_string_literal: true

require "rails_helper"

describe Admin::AnnouncementPolicy do
  describe "permissions" do
    include_context "policy permissions"

    let(:draft) { build(:announcement, status: :draft) }

    permissions :index?, :show?, :create? do
      it "permits super admins only" do
        expect(subject).to permit(super_admin, Announcement)
        expect(subject).not_to permit(cluster_admin, Announcement)
        expect(subject).not_to permit(admin, Announcement)
        expect(subject).not_to permit(user, Announcement)
      end
    end

    permissions :update?, :preview?, :deliver? do
      it "permits super admins, for drafts only" do
        expect(subject).to permit(super_admin, draft)
        expect(subject).not_to permit(cluster_admin, draft)
        %i[pending sent sent_email_only error].each do |status|
          expect(subject).not_to permit(super_admin, build(:announcement, status: status))
        end
      end
    end
  end

  describe "permitted_attributes" do
    let(:actor) { create(:super_admin) }

    it "allows test mode only when creating" do
      expect(described_class.new(actor, Announcement).permitted_attributes).to eq(%i[subject body test_mode])
      expect(described_class.new(actor, create(:announcement)).permitted_attributes).to eq(%i[subject body])
    end
  end

  describe "scope" do
    let!(:announcement) { create(:announcement) }

    it "returns all announcements for super admins and none for others" do
      expect(described_class::Scope.new(create(:super_admin), Announcement.all).resolve).to eq([announcement])
      expect(described_class::Scope.new(create(:admin), Announcement.all).resolve).to be_empty
    end
  end
end
