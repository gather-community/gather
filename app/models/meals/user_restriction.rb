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
module Meals
  # Join model for a person and a dietary restriction they've chosen on their profile.
  class UserRestriction < ApplicationRecord
    acts_as_tenant :cluster

    belongs_to :user, inverse_of: :meal_user_restrictions
    belongs_to :restriction, class_name: "Meals::Restriction", inverse_of: :user_restrictions
  end
end
