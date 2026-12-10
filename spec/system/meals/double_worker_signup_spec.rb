# frozen_string_literal: true

require "rails_helper"

describe "assigning the same worker twice on the meal form", js: true do
  let!(:actor) { create(:meals_coordinator) }
  let!(:worker) { create(:user) }
  let(:formula) { create(:meal_formula, :with_two_roles, is_default: true) }
  let(:ac_role) { formula.roles.detect { |r| r.title == "Assistant Cook" } }
  let!(:meal) { create(:meal, formula: formula, asst_cooks: [worker]) }
  let(:ac_selector) { "#assignment-fields div[data-role-id='#{ac_role.id}']" }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "role doesn't allow double signups" do
    visit(edit_meal_path(meal))
    find("#{ac_selector} a.add_fields").click
    select2(worker.name, from: all("#{ac_selector} select")[1])
    click_button("Save")

    expect(page).to have_content("This person is already signed up for Assistant Cook for this meal")
    expect(meal.assignments.reload.where(role: ac_role).count).to eq(1)
  end

  scenario "role allows double signups" do
    ac_role.update!(double_signups_allowed: true)
    visit(edit_meal_path(meal))
    find("#{ac_selector} a.add_fields").click
    select2(worker.name, from: all("#{ac_selector} select")[1])
    click_button("Save")

    expect_success
    expect(meal.assignments.reload.where(role: ac_role).pluck(:user_id)).to eq([worker.id, worker.id])
  end
end
