# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionTypePolicy do
  describe "permissions" do
    include_context "policy permissions"
    let(:transaction_type) { create(:transaction_type) }
    let(:record) { transaction_type }

    permissions :index?, :show?, :new?, :edit?, :create?, :update?, :deactivate?, :destroy? do
      it_behaves_like "permits admins or special role but not regular users", :biller
    end

    permissions :activate? do
      before { record.deactivate }
      it_behaves_like "permits admins or special role but not regular users", :biller
    end

    permissions :destroy? do
      context "when in use" do
        before { create(:transaction, built_in_type_id: nil, custom_type: transaction_type) }
        it_behaves_like "forbids all"
      end
    end
  end

  describe "scope" do
    include_context "policy scopes"
    let(:klass) { Billing::TransactionType }
    let!(:objs_in_community) { create_list(:transaction_type, 2) }
    let!(:objs_in_cluster) { create_list(:transaction_type, 2, community: communityB) }

    it_behaves_like "permits only admins or special role in community", :biller
  end

  describe "permitted attributes" do
    include_context "policy permissions"
    let(:type) { create(:transaction_type) }
    subject(:permitted) { described_class.new(biller, type).permitted_attributes }

    it "allows every field for an unused type" do
      expect(permitted).to match_array(%i[code label effect unit manual])
    end

    it "allows only manual once the type is in use" do
      create(:transaction, built_in_type_id: nil, custom_type: type)
      expect(permitted).to eq(%i[manual])
    end
  end
end
