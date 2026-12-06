# frozen_string_literal: true

require "rails_helper"

describe DomainDecorator do
  describe "#community_names" do
    let(:zorp) { create(:community, name: "Zorp") }
    let(:domain) { create(:domain, communities: [zorp, Defaults.community]).decorate }

    it "lists the communities alphabetically" do
      expect(domain.community_names).to eq("Default, Zorp")
    end
  end
end
