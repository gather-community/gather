# frozen_string_literal: true

# Created for the signup parts model (#1133) but never used by any code. It had no cluster_id and no
# foreign keys. If restrictions on signup parts are built later, they should get a join model.
class DropMealRestrictionsSignupParts < ActiveRecord::Migration[8.1]
  def up
    drop_table(:meal_restrictions_signup_parts)
  end

  def down
    create_join_table(:meal_restrictions, :meal_signup_parts) do |t|
      t.index(%i[meal_restriction_id meal_signup_part_id], name: "restriction_signup_part_index")
      t.index(%i[meal_signup_part_id meal_restriction_id], name: "signup_part_restriction_index")
    end
  end
end
