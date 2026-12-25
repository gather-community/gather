# frozen_string_literal: true

require "rails_helper"

describe Meals::UserRestriction do
  let(:user) { create(:user) }
  let(:gluten) { create(:restriction, contains: "Gluten", absence: "Gluten-free") }
  let(:nuts) { create(:restriction, contains: "Nuts", absence: "Nut-free") }

  it "is created in the user's cluster when restrictions are chosen on the profile" do
    user.update!(meal_restriction_ids: [gluten.id, nuts.id])
    links = described_class.where(user: user)
    expect(links.map(&:restriction)).to contain_exactly(gluten, nuts)
    expect(links.map(&:cluster_id).uniq).to eq([user.cluster_id])
  end

  it "is destroyed with its restriction" do
    user.update!(meal_restriction_ids: [gluten.id, nuts.id])
    gluten.destroy
    expect(user.reload.meal_restrictions).to contain_exactly(nuts)
  end

  it "is destroyed with its user" do
    user.update!(meal_restriction_ids: [gluten.id])
    user.destroy
    expect(described_class.count).to eq(0)
  end
end
