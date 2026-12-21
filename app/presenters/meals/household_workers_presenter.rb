# frozen_string_literal: true

module Meals
  # Assembles data for the household worker form.
  class HouseholdWorkersPresenter
    attr_accessor :meal, :household

    def initialize(meal, household)
      self.meal = meal
      self.household = household
    end

    def existing?
      existing.any?
    end

    def no_open?
      open_counts.none?
    end

    def total_needed
      open_counts.sum { |c| c[:count] }
    end

    def eligible_workers
      household.full_access_users
    end

    def existing
      @existing ||= meal.assignments.where(user_id: household.users.pluck(:id)).by_role
    end

    def open
      @open ||= open_counts.flat_map { |count| slots_for(count[:role], count[:count]) }
    end

    private

    def open_counts
      @open_counts ||= meal.roles.map do |role|
        saved = meal.assignments.count { |a| a.persisted? && a.role_id == role.id }
        if (count = role.count_per_meal - saved).positive?
          {role: role, count: count}
        end
      end.compact
    end

    def slots_for(role, count)
      unsaved = unsaved_assignments_by_role.fetch(role.id, []).first(count)
      unsaved + Array.new(count - unsaved.size) { meal.assignments.build(role: role) }
    end

    def unsaved_assignments_by_role
      @unsaved_assignments_by_role ||= meal.assignments.select(&:new_record?).group_by(&:role_id)
    end
  end
end
