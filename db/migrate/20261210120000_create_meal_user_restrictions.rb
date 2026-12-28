# frozen_string_literal: true

# The dietary restrictions a person has chosen on their profile. A tenant-scoped join model, like
# the app's other links (group memberships, meal invitations), rather than a bare join table.
class CreateMealUserRestrictions < ActiveRecord::Migration[8.1]
  def change
    create_table(:meal_user_restrictions) do |t|
      t.references(:cluster, null: false, foreign_key: true, index: true)
      t.references(:user, null: false, foreign_key: true, index: false)
      t.references(:restriction, null: false, foreign_key: {to_table: :meal_restrictions}, index: true)
      t.timestamps
      t.index(%i[user_id restriction_id], unique: true)
    end
  end
end
