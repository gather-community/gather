# frozen_string_literal: true

require "rails_helper"

describe Billing::Transaction do
  describe "TYPES" do
    it "has a label for every type" do
      described_class::TYPES.each do |type|
        expect(I18n.exists?("transaction_codes.#{type.code}", :en)).to be(true), "No label for #{type.code}"
      end
    end
  end
end
