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
require "rails_helper"

describe Meals::Assignment do
  describe "ordering" do
    let!(:role1) { create(:meal_role, :head_cook) }
    let!(:role2) { create(:meal_role, title: "B") }
    let!(:role3) { create(:meal_role, title: "A") }
    let(:formula) { create(:meal_formula, roles: [role1, role2, role3]) }
    let!(:meal) { create(:meal, formula: formula, head_cook: false) }
    let!(:assignment1) { create(:meal_assignment, meal: meal, role: role1) }
    let!(:assignment2) { create(:meal_assignment, meal: meal, role: role2) }
    let!(:assignment3) { create(:meal_assignment, meal: meal, role: role3) }

    describe ".by_role" do
      it "orders by role title, head cook first" do
        expect(described_class.by_role.to_a).to eq([assignment1, assignment3, assignment2])
      end
    end

    describe "#<=>" do
      it do
        expect(assignment1 <=> assignment1).to eq(0)
        expect(assignment1 <=> assignment2).to eq(1)
        expect(assignment1 <=> assignment3).to eq(1)
        expect(assignment2 <=> assignment1).to eq(-1)
        expect(assignment2 <=> assignment2).to eq(0)
        expect(assignment2 <=> assignment3).to eq(1)
        expect(assignment3 <=> assignment1).to eq(-1)
        expect(assignment3 <=> assignment2).to eq(-1)
        expect(assignment3 <=> assignment3).to eq(0)
      end
    end
  end

  describe "timing" do
    let(:formula) { create(:meal_formula, roles: [create(:meal_role, :head_cook), role]) }
    let(:meal) { create(:meal, formula: formula, served_at: "2017-01-01 12:00") }
    let(:assignment) { create(:meal_assignment, meal: meal, role: role) }

    context "for date_time role" do
      let(:role) { create(:meal_role, time_type: "date_time", shift_start: -120, shift_end: 30) }

      it do
        expect(assignment.starts_at).to eq(Time.zone.parse("2017-01-01 10:00"))
        expect(assignment.ends_at).to eq(Time.zone.parse("2017-01-01 12:30"))
      end
    end

    context "for date_only role" do
      let(:role) { create(:meal_role, time_type: "date_only") }

      it do
        expect(assignment.starts_at).to eq(Date.parse("2017-01-01"))
        expect(assignment.ends_at).to eq(Date.parse("2017-01-01"))
      end
    end
  end

  describe "validation" do
    describe "role" do
      let(:formula) { create(:meal_formula, :with_two_roles) }

      context "on create" do
        let(:meal) { build(:meal, formula: formula, head_cook: false) }
        subject(:assignment) { build(:meal_assignment, meal: meal, role: role, user: create(:user)) }

        context "with valid role" do
          let(:role) { formula.head_cook_role }
          it { is_expected.to be_valid }
        end

        context "with invalid role" do
          let(:role) { create(:meal_role, title: "Foo") }
          it { is_expected.to have_errors(user_id: /Role 'Foo' does not match the selected formula/) }
        end

        context "when the meal has no formula yet" do
          let(:meal) { build(:meal, formula: nil, head_cook: false) }
          let(:role) { formula.head_cook_role }

          it "leaves the missing formula to the meal's validation" do
            expect(assignment).to be_valid
            expect(meal).to have_errors(formula_id: /can't be blank/)
          end
        end
      end

      context "on update" do
        let!(:meal) { create(:meal, formula: formula, head_cook: create(:user), asst_cooks: [create(:user)]) }
        subject(:assignment) { meal.assignments[1] }

        before do
          formula.roles.delete(formula.roles.detect { |r| r.title == "Assistant Cook" })
        end

        context "with now-invalid role" do
          it "does not error on update!" do
            assignment.update!(user: create(:user))
          end
        end
      end
    end

    describe "double signups" do
      let(:formula) { create(:meal_formula, :with_two_roles) }
      let(:asst_role) { formula.roles.detect { |r| r.title == "Assistant Cook" } }
      let(:user) { create(:user) }
      let(:other_user) { create(:user) }
      let!(:meal) { create(:meal, formula: formula, asst_cooks: [user]) }

      context "when role doesn't allow double signups" do
        it "rejects a second assignment for the same person and role" do
          assignment = build(:meal_assignment, meal: Meals::Meal.find(meal.id), role: asst_role, user: user)
          expect(assignment).to have_errors(user_id: /already signed up for Assistant Cook/)
        end

        it "allows the same person in a different role" do
          assignment = build(:meal_assignment, meal: Meals::Meal.find(meal.id), role: formula.head_cook_role,
            user: user)
          expect(assignment).not_to have_errors(user_id: /already signed up/)
        end

        it "allows a different person in the same role" do
          assignment = build(:meal_assignment, meal: Meals::Meal.find(meal.id), role: asst_role,
            user: other_user)
          expect(assignment).to be_valid
        end

        it "rejects changing an assignment to a person already in that role" do
          other = create(:meal_assignment, meal: meal, role: asst_role, user: other_user)
          other.user = user
          expect(other).to have_errors(user_id: /already signed up/)
        end

        it "rejects duplicates submitted together through the meal's nested attributes" do
          meal = Meals::Meal.find(self.meal.id)
          meal.assign_attributes(assignments_attributes: [
            {role_id: asst_role.id, user_id: other_user.id},
            {role_id: asst_role.id, user_id: other_user.id}
          ])
          expect(meal.save).to be(false)
          new_assignments = meal.assignments.select(&:new_record?)
          expect(new_assignments[0].errors[:user_id]).to be_empty
          expect(new_assignments[1].errors[:user_id]).to contain_exactly(/already signed up/)
        end

        it "puts the error on the new assignment, not the saved one" do
          meal = Meals::Meal.find(self.meal.id)
          meal.assign_attributes(assignments_attributes: [{role_id: asst_role.id, user_id: user.id}])
          expect(meal.save).to be(false)
          saved, unsaved = meal.assignments.select { |a| a.role_id == asst_role.id }.partition(&:persisted?)
          expect(saved[0].errors[:user_id]).to be_empty
          expect(unsaved[0].errors[:user_id]).to contain_exactly(/already signed up/)
        end

        it "allows replacing a person by removing the old assignment in the same save" do
          meal = Meals::Meal.find(self.meal.id)
          old = meal.assignments.detect { |a| a.role_id == asst_role.id }
          meal.assign_attributes(assignments_attributes: [
            {id: old.id, _destroy: "1"},
            {role_id: asst_role.id, user_id: user.id}
          ])
          expect(meal.save).to be(true)
          expect(meal.reload.assignments.where(role: asst_role).pluck(:user_id)).to eq([user.id])
        end

        it "doesn't block editing a meal that already has duplicates" do
          dupe = build(:meal_assignment, meal: meal, role: asst_role, user: user)
          dupe.save!(validate: false)
          meal = Meals::Meal.find(self.meal.id)
          meal.assignments.each { |a| a.cook_menu_reminder_count += 1 }
          meal.capacity = 50
          expect(meal.save).to be(true)
        end
      end

      context "when role allows double signups" do
        before { asst_role.update!(double_signups_allowed: true) }

        it "allows a second assignment for the same person and role" do
          assignment = build(:meal_assignment, meal: Meals::Meal.find(meal.id), role: asst_role, user: user)
          expect(assignment).to be_valid
        end
      end
    end
  end
end
