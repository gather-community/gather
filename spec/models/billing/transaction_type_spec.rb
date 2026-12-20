# frozen_string_literal: true

require "rails_helper"

describe Billing::TransactionType do
  let(:type) { create(:transaction_type, code: "guest-room", label: "Guest Room", unit: "night") }

  describe "DB constraints" do
    it "rejects codes with uppercase letters or other characters" do
      expect { type.update_columns(code: "Guest Room") }.to raise_error(ActiveRecord::StatementInvalid)
    end

    it "rejects unknown effects" do
      expect { type.update_columns(effect: "sideways") }.to raise_error(ActiveRecord::StatementInvalid)
    end

    it "keeps codes unique within a community" do
      expect { create(:transaction_type, code: type.code) }.to raise_error(ActiveRecord::RecordNotUnique)
      expect { create(:transaction_type, code: type.code, community: create(:community)) }.not_to raise_error
    end
  end

  describe "#effect" do
    it "is a symbol, like a built-in type's" do
      expect(type.effect).to eq(:increase)
      expect(type).to be_increaser
    end
  end

  describe "#in_use?" do
    it "is false for an unused type" do
      expect(type).not_to be_in_use
    end

    it "is true once a transaction uses it" do
      create(:transaction, built_in_type_id: nil, custom_type: type)
      expect(type).to be_in_use
    end

    it "is true once a template uses it" do
      type.update!(unit: nil)
      create(:billing_template, built_in_type_id: nil, custom_type: type)
      expect(type).to be_in_use
    end
  end

  context "when in use" do
    before { create(:transaction, built_in_type_id: nil, custom_type: type) }

    it "raises on a change to a locked attribute" do
      %i[code label effect unit].zip(["new-code", "New", :decrease, "hour"]).each do |attr, value|
        type.reload
        expect { type.update!(attr => value) }.to raise_error(described_class::LockedError), attr.to_s
      end
    end

    it "allows changing manual and deactivating" do
      expect { type.update!(manual: false) }.not_to raise_error
      expect { type.deactivate }.not_to raise_error
    end

    it "can't be destroyed, per the DB" do
      expect { type.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end

  describe ".find_by_select_value" do
    it "finds built-in and custom types, but not another community's" do
      expect(described_class.find_by_select_value("built_in:meal", community_id: type.community_id))
        .to eq(Billing::BuiltInTransactionType["meal"])
      expect(described_class.find_by_select_value(type.select_value,
        community_id: type.community_id)).to eq(type)
      expect(described_class.find_by_select_value(type.select_value,
        community_id: create(:community).id)).to be_nil
      expect(described_class.find_by_select_value("junk", community_id: type.community_id)).to be_nil
    end
  end
end
