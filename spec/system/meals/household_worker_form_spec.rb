# frozen_string_literal: true

require "rails_helper"

describe "household worker form", js: true do
  let!(:user) { create(:user) }
  let!(:other_user) { create(:user, household: user.household) }
  let(:formula) { create(:meal_formula, :with_two_roles, name: "Fmla A") }
  let!(:meal) do
    create(:meal, formula: formula, head_cook: false)
  end

  before do
    use_user_subdomain(user)
    login_as(user, scope: :user)
  end

  context "with no existing meal jobs in household" do
    context "with unfilled jobs" do
      scenario do
        visit(meal_path(meal))
        expect(page).not_to have_content("person from your household is helping")
        expect(page).to have_content("This meal still needs 2 workers")

        click_on("Help Out")
        select(user.name, from: "Head Cook")
        click_on("Save")

        expect(page).to have_content("1 person from your household is helping")
        expect(page).to have_content("This meal still needs 1 worker")

        click_on("Help Out")
        select(other_user.name, from: "Assistant Cook")
        click_on("Save")

        expect(page).to have_content("2 people from your household are helping")
        expect(page).not_to have_content("This meal still needs")
      end
    end

    context "with all jobs filled" do
      let!(:assign1) { create(:meal_assignment, meal: meal, role: formula.head_cook_role) }
      let!(:assign2) { create(:meal_assignment, meal: meal, role: formula.roles[1]) }

      scenario do
        visit(meal_path(meal))
        expect(page).not_to have_content("person from your household is helping")
        expect(page).not_to have_content("This meal still needs")
        expect(page).to have_content("This meal doesn't need any more workers")
      end
    end
  end

  context "with existing meal jobs in household" do
    let(:other_user) { create(:user, household: user.household) }
    let!(:assign) { create(:meal_assignment, meal: meal, role: formula.head_cook_role, user: other_user) }

    scenario do
      visit(meal_path(meal))
      expect(page).to have_content("person from your household is helping")
      expect(page).to have_content("#{other_user.name} - Head Cook")
      expect(page).to have_content("This meal still needs")

      within(find("#household-worker-info")) do
        find("a.delete-assign").click
        click_modal_button
      end

      expect(page).not_to have_content("person from your household is helping")
      expect(page).not_to have_content("#{other_user.name} - Head Cook")
    end
  end

  context "when someone is already signed up for a role with more than one slot" do
    let(:asst_role) { formula.roles.detect { |r| r.title == "Assistant Cook" } }
    let!(:assign) { create(:meal_assignment, meal: meal, role: asst_role, user: user) }

    before { asst_role.update!(count_per_meal: 3) }

    scenario "signing them up again for the same role" do
      visit(meal_path(meal))
      expect(page).to have_content("#{user.name} - Assistant Cook")

      click_on("Help Out")
      all("select", id: /assignments_attributes_\d+_user_id/)[1].select(user.name)
      all("select", id: /assignments_attributes_\d+_user_id/)[2].select(other_user.name)
      click_on("Save")

      expect(page).to have_content("This person is already signed up for Assistant Cook for this meal")
      expect(meal.assignments.reload.map(&:user)).to contain_exactly(user)

      all("select", id: /assignments_attributes_\d+_user_id/)[1].select("")
      click_on("Save")
      expect(page).to have_content("2 people from your household are helping")
      expect(page).to have_content("#{other_user.name} - Assistant Cook")
      expect(meal.assignments.reload.map(&:user)).to contain_exactly(user, other_user)
    end

    context "when the role allows double signups" do
      before { asst_role.update!(double_signups_allowed: true) }

      scenario "signing them up again for the same role" do
        visit(meal_path(meal))
        click_on("Help Out")
        all("select", id: /assignments_attributes_\d+_user_id/)[1].select(user.name)
        click_on("Save")

        expect(page).to have_content("2 people from your household are helping")
        expect(meal.assignments.reload.map(&:user)).to contain_exactly(user, user)
      end
    end
  end
end
