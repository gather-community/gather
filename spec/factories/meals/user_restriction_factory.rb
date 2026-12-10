# frozen_string_literal: true

# == Schema Information
#
# Table name: meal_user_restrictions
#
#  id             :bigint           not null, primary key
#  cluster_id     :bigint           not null
#  created_at     :datetime         not null
#  restriction_id :bigint           not null
#  updated_at     :datetime         not null
#  user_id        :bigint           not null
#
FactoryBot.define do
  factory :meal_user_restriction, class: "Meals::UserRestriction" do
    user
    restriction
  end
end
