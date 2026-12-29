# frozen_string_literal: true

require "rails_helper"

describe "calendars", js: true do
  include_context "photo uploads"

  let(:actor) { create(:admin) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  context "with no calendars" do
    scenario "index" do
      visit(calendars_path)
      expect(page).to have_title("Calendars")
      expect(page).to have_content("No calendars found.")
    end
  end

  context "with calendars" do
    let!(:group) { create(:calendar_group, name: "Group") }
    let!(:calendars) do
      [
        create(:calendar, name: "Cal1", group: nil),
        create(:calendar, name: "Cal2", group: group),
        create(:calendar, name: "Cal3", group: group),
        create(:calendar, name: "Cal4", group: nil),
        create(:calendar, name: "Cal5", group: nil)
      ]
    end
    let(:edit_path) { edit_calendar_path(calendars.first) }

    it_behaves_like "photo upload widget"

    scenario "index and rank change" do
      visit(calendars_path)
      expect(page).to have_title("Calendars")
      expect(page).to have_css("table.index tr", count: 7) # Header plus 6 rows
      expect(page).to have_content(/Group.+  Cal2.+  Cal3.+Cal1.+Cal4.+Cal5/m)
      all(".move-links .down")[0].click
      expect(page).to have_content(/Cal1.+Group.+  Cal2.+  Cal3.+Cal4.+Cal5/m)
      all(".move-links .up")[5].click
      expect(page).to have_content(/Cal1.+Group.+  Cal2.+  Cal3.+Cal5.+Cal4/m)
      all(".move-links .up")[3].click
      expect(page).to have_content(/Cal1.+Group.+  Cal3.+  Cal2.+Cal5.+Cal4/m)
    end

    context "as calendar coordinator" do
      let(:actor) { create(:calendar_coordinator) }

      scenario "index without admin-only controls" do
        visit(calendars_path)
        expect(page).to have_title("Calendars")
        expect(page).to have_content(/Group.+  Cal2.+  Cal3.+Cal1.+Cal4.+Cal5/m)
        expect(page).to have_link("Create Calendar")
        expect(page).not_to have_link("Create Group")
        within("table.index") do
          expect(page).to have_link("Cal1")
          expect(page).not_to have_link("Group")
          expect(page).not_to have_css(".move-links")
        end
      end
    end

    scenario "create and update calendar" do
      visit(calendars_path)
      click_link("Create Calendar")
      expect_no_image_and_drop_file("cooper.jpg")
      click_button("Save")

      expect_validation_error
      expect_image_upload(state: :existing, path: /cooper/)
      fill_in("Name", with: "Foo Bar")
      fill_in("Abbreviation", with: "Bar")
      select("Yes", from: "Can host meals?")
      select("Month", from: "Calendar View")
      fill_in("Guidelines", with: "Don't do bad stuff")
      click_button("Save")
      expect_success
      expect(page).to have_content(/Group.+  Cal2.+  Cal3.+Cal1.+Cal4.+Cal5.+Foo Bar/m)

      click_link("Foo Bar")
      expect(page).to have_title("Foo Bar")
      click_link("Edit")
      expect(page).to have_title("Calendar: Foo Bar")
      expect_image_upload(state: :existing, path: /cooper/)
      drop_in_dropzone(fixture_file_path("chomsky.jpg"))
      expect_image_upload(state: :new)
      fill_in("Name", with: "Baz Qux")
      all(".swatch")[3].click
      expect(page).to have_field("Color", with: Calendars::Calendar::COLORS[3])
      select("Group", from: "Calendar Group")
      click_button("Save")
      expect_success
      expect(page).to have_content(/Group.+  Cal2.+  Cal3.+  Baz Qux.+Cal1.+Cal4.+Cal5/m)

      expect(page).to have_css("table tr td", text: "Baz Qux")
    end

    scenario "overlaps can't be turned off while the calendar has repeating events" do
      calendar = calendars.first
      calendar.update!(allow_overlap: true)
      start = 1.day.from_now.change(hour: 18)
      create(:event, calendar: calendar, starts_at: start, ends_at: start + 1.hour,
        recurrence_rule: IceCube::Rule.weekly.to_hash)

      visit(edit_calendar_path(calendar))
      uncheck("Events can overlap each other?")
      click_button("Save")

      expect_validation_error
      expect(page).to have_content("must stay on while this calendar has repeating events")
      expect(calendar.reload.allow_overlap).to be(true)
    end

    scenario "deactivate/activate/delete calendar" do
      visit(edit_calendar_path(calendars.first))
      click_on("Deactivate")
      click_modal_button
      expect_success
      expect(page).to have_title("#{calendars.first.name} (Inactive)")
      click_on("reactivate it")
      expect_success
      expect(page).to have_title(calendars.first.name)
      expect(page).not_to have_content("#{calendars.first.name} (Inactive)")
      click_on("Edit")
      click_on("Delete")
      click_modal_button
      expect_success
      expect(page).not_to have_content(calendars.first.name)
    end

    scenario "create, update, destroy group" do
      visit(calendars_path)
      click_on("Create Group")
      click_button("Save")
      expect_validation_error

      fill_in("Name", with: "Group2")
      click_button("Save")
      expect_success
      expect(page).to have_content(/Group.+  Cal2.+  Cal3.+Cal1.+Cal4.+Cal5.+Group2/m)

      click_on("Group2")
      fill_in("Name", with: "Group2.1")
      click_button("Save")
      expect_success
      expect(page).to have_content("Group2.1")

      click_on("Group")
      click_on("Delete")
      click_modal_button
      expect_success
      # Cal1 and Cal3 have the same rank (2) after group is deleted. Cal1 comes first
      # because it is first alphabetically.
      expect(page).to have_content(/Cal2.+Cal1.+Cal3.+Cal4.+Cal5.+Group2.1/m)
    end

    context "with charge types" do
      let!(:guest_type) { create(:transaction_type, :with_unit, label: "Guest Stay") }
      let!(:credit_type) { create(:transaction_type, :with_unit, :credit, label: "Refund") }
      let(:calendar) { calendars.first }

      scenario "set, change and turn off a calendar's rate, and see its history" do
        visit(calendar_path(calendar))
        expect(page).to have_content("This calendar has never charged for bookings.")
        click_on("Edit")

        expect(page).to have_select("Charge Type", options: ["No charge", "Guest Stay"])
        select("Guest Stay", from: "Charge Type")
        select("Night", from: "Charge Per")
        fill_in("Rate", with: "15.123456")
        click_button("Save")
        expect_validation_error
        expect(page).to have_content("can have at most 4 decimal places")

        fill_in("Rate", with: "15")
        click_button("Save")
        expect_success
        click_on(calendar.name)
        expect(page).to have_content("$15.00 per night (Guest Stay)")
        within("table.rate-history") do
          expect(page).to have_content(/Guest Stay\s+Night\s+\$15\.00\s+#{actor.name}/)
        end

        click_on("Edit")
        expect(page).to have_field("Rate", with: "15.00")
        fill_in("Rate", with: "17.5")
        click_button("Save")
        expect_success

        click_on(calendar.name)
        click_on("Edit")
        select("No charge", from: "Charge Type")
        click_button("Save")
        expect_success

        click_on(calendar.name)
        expect(page).to have_content(/Current Rate\s+No charge/)
        expect(page).to have_css("table.rate-history tr", count: 4) # Header plus 3 rows
        expect(page).to have_content(/Charges turned off.+\$17\.50.+\$15\.00/m)
      end
    end

    context "with system calendar" do
      let!(:calendar) { create(:community_meals_calendar, name: "Cmty Meals") }

      scenario "edit system calendar" do
        visit(calendars_path)
        click_on("Cmty Meals")
        expect(page).not_to have_content("Rate History")
        click_on("Edit")
        expect(page).not_to have_content("Charge Type")
        fill_in("Name", with: "Cmty Mealz")
        drop_in_dropzone(fixture_file_path("chomsky.jpg"))
        click_on("Save")

        expect_success
        click_on("Cmty Mealz")
        click_on("Edit")
        expect_image_upload(state: :existing, path: /chomsky/)

        click_on("Deactivate")
        expect_modal(text: /Are you sure you want to/) # Not missing translation
        click_modal_button
        expect_success
        expect(page).to have_content("Cmty Mealz (Inactive)")
      end
    end
  end
end
