# frozen_string_literal: true

# == Schema Information
#
# Table name: meal_assignments
#
#  id                       :integer          not null, primary key
#  cluster_id               :integer          not null
#  cook_menu_reminder_count :integer          default(0), not null
#  created_at               :datetime         not null
#  meal_id                  :integer          not null
#  role_id                  :bigint           not null
#  updated_at               :datetime         not null
#  user_id                  :integer          not null
#
module Meals
  # Models an assignment of a worker to a meal for a meal role.
  class Assignment < ApplicationRecord
    include Wisper.model

    acts_as_tenant :cluster

    attr_accessor :syncing
    alias syncing? syncing

    scope :oldest_first, -> { joins(:meal).order("meals.served_at") }
    scope :by_role, lambda {
      # We need to write this join as SQL or the cluster gem messes things up in some cases.
      joins("LEFT JOIN meal_roles ON meal_roles.id = meal_assignments.role_id").merge(Meals::Role.by_title)
    }
    scope :head_cook_role, -> { merge(Meals::Role.head_cook) }

    belongs_to :user, inverse_of: :meal_assignments
    belongs_to :meal, class_name: "Meals::Meal", inverse_of: :assignments
    belongs_to :role, class_name: "Meals::Role"

    delegate :head_cook?, :date_time?, to: :role
    delegate :title, to: :role, prefix: true
    delegate :community, to: :meal

    validate :role_matches_formula
    validate :no_double_signups

    def empty?
      user_id.blank?
    end

    def starts_at
      role.date_time? ? meal.served_at + role.shift_start.minutes : meal.served_at.to_date
    end

    def ends_at
      role.date_time? ? meal.served_at + role.shift_end.minutes : meal.served_at.to_date
    end

    def elapsed_time
      starts_at.nil? || ends_at.nil? ? nil : ends_at - starts_at
    end

    def <=>(other)
      [(head_cook? ? 1 : 0), role.title] <=> [(other.head_cook? ? 1 : 0), other.role.title]
    end

    def linked_to_work_assignment?
      # We get a list of all shifts this meal is linked to (may be none), and if any of them match the
      # role ID for this assignment, we know they must be linked. We don't need to check the user
      # because we know the system keeps them in sync.
      meal.work_shifts.map(&:meal_role_id).include?(role_id)
    end

    # Satisfies a duck type with Work::Assignment
    def job_title
      role.title
    end

    # Satisfies a duck type with Work::Assignment
    def job_description
      role.description
    end

    def linkable
      meal
    end

    private

    def shift_time_offset(start_or_end)
      community.settings.meals.default_shift_times[start_or_end][role].minutes
    end

    def no_double_signups
      return unless check_for_double_signup?
      errors.add(:user_id, :already_assigned, role: role.title) if duplicates_earlier_assignment?
    end

    def check_for_double_signup?
      complete_and_live? && !role.double_signups_allowed? && slot_changed?
    end

    # Syncs from a work shift are skipped because the shift enforces the same rule.
    def complete_and_live?
      user_id.present? && role.present? && meal.present? && !syncing? && !marked_for_destruction?
    end

    def slot_changed?
      new_record? || will_save_change_to_user_id? || will_save_change_to_role_id?
    end

    def duplicates_earlier_assignment?
      earlier_duplicate_in_memory? || duplicate_in_database?
    end

    def earlier_duplicate_in_memory?
      loaded = meal.assignments.target
      own_index = loaded.index { |a| a.equal?(self) } || loaded.size
      loaded.each_with_index.any? { |other, index| earlier_duplicate?(other, index < own_index) }
    end

    def earlier_duplicate?(other, comes_before)
      return false if other.equal?(self) || other.marked_for_destruction? || !same_slot?(other)
      other.persisted? || (new_record? && comes_before)
    end

    def duplicate_in_database?
      ids_in_memory = meal.assignments.target.map(&:id) << id
      self.class.where(meal_id: meal_id, role_id: role_id, user_id: user_id)
        .where.not(id: ids_in_memory.compact).exists?
    end

    def same_slot?(other)
      other.user_id == user_id && other.role_id == role_id
    end

    def role_matches_formula
      # Without a formula there's nothing to match. The meal's own validation reports the missing formula.
      return if persisted? || meal&.formula.nil? || meal.formula.role_ids.include?(role_id)
      # We add the error on user_id b/c that's what's shown in the form.
      errors.add(:user_id, :role_not_in_formula, role: role.title)
    end
  end
end
