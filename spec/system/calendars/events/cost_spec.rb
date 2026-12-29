# frozen_string_literal: true

require "rails_helper"

# The Cost field on the event form, for calendars that charge for bookings (Calendars::Rate).
describe "event cost", js: true do
  let(:community) { create(:community) }
  let(:user) { create(:user, community: community) }
  let(:calendar) { create(:calendar, community: community, name: "Guest Room", allow_overlap: true) }
  let(:type) { create(:transaction_type, :with_unit, community: community, label: "Guest Stay") }
  # A Friday afternoon, next week.
  let(:start) { Time.zone.now.next_week.midnight + 4.days + 15.hours }

  before do
    use_user_subdomain(user)
    login_as(user, scope: :user)
  end

  def visit_new(starts_at, ends_at)
    visit(new_calendar_event_path(calendar, start: starts_at.strftime("%Y-%m-%d %H:%M"),
      end: ends_at.strftime("%Y-%m-%d %H:%M")))
  end

  def move_end_to(time)
    page.execute_script("$('.calendars_event_ends_at .datetimepicker').data('DateTimePicker')" \
      ".date(moment('#{time.strftime("%Y-%m-%dT%H:%M")}'))")
  end

  context "on a calendar that charges per night" do
    before { create(:calendar_rate, calendar: calendar, type: type, charge_per: :night, rate: 15) }

    scenario "the cost follows the times, and is saved with the booking's rate" do
      visit_new(start, start + 20.hours)
      expect(page).to have_css("#calendars_event_cost_field", text: "$15.00 (1 × $15.00 per night)")

      move_end_to(start + 2.days)
      expect(page).to have_css("#calendars_event_cost_field", text: "$30.00 (2 × $15.00 per night)")

      fill_in("Event Name", with: "Mom visits")
      click_on("Save")
      expect_success
      eventlet = Calendars::Event.find_by!(name: "Mom visits").eventlets.first
      expect(eventlet.calendar_rate).to eq(calendar.current_rate)
    end

    scenario "a booking keeps its rate after the calendar's rate changes" do
      event = create(:event, calendar: calendar, creator: user, starts_at: start, ends_at: start + 1.day)
      create(:calendar_rate, calendar: calendar, type: type, charge_per: :night, rate: 25)
      visit(edit_calendar_event_path(calendar, event))
      expect(page).to have_css("#calendars_event_cost_field", text: "$15.00 (1 × $15.00 per night)")
    end

    scenario "a repeating booking shows one occurrence's cost and explains rate changes" do
      visit_new(start, start + 20.hours)
      select("Weekly", from: "Repeats")
      fill_in("Event Name", with: "Weekly guest")
      click_on("Save")
      expect_success
      event = Calendars::Event.find_by!(name: "Weekly guest")
      visit(edit_calendar_event_path(calendar, event))
      expect(page).to have_css("#calendars_event_cost_field", text: "$15.00 (1 × $15.00 per night)")
      expect(page).to have_content("later occurrences are charged at the new rate")
    end
  end

  scenario "an hourly cost follows the All-Day setting" do
    create(:calendar_rate, calendar: calendar, type: type, charge_per: :hour, rate: 10)
    visit_new(start, start + 1.hour)
    expect(page).to have_css("#calendars_event_cost_field", text: "$10.00 (1 × $10.00 per night)")
    check("All-Day Event?")
    expect(page).to have_css("#calendars_event_cost_field", text: "$240.00 (24 × $10.00 per night)")
  end

  scenario "no Cost field on a calendar that doesn't charge" do
    visit_new(start, start + 1.hour)
    expect(page).to have_field("Event Name")
    expect(page).not_to have_content("Cost")
  end
end
