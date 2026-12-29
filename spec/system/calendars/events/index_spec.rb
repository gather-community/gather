# frozen_string_literal: true

require "rails_helper"

describe "event calendar", js: true do
  let(:actor) { create(:user) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  context "with a meal event and a non-meal event" do
    let!(:calendar1) { create(:calendar, name: "Foo Room", selected_by_default: true) }
    let!(:calendar2) { create(:calendar, name: "Bar Room") }
    let!(:meals_calendar) { create(:community_meals_calendar, name: "Meals") }
    let(:time) { Time.current.midnight + 9.hours }

    # This is the start of the month that should be showing on the calendar after two clicks on
    # 'next week' and one click on 'month view'.
    let(:time2) { (Time.current.end_of_week(:sunday) + 1.day + 1.week).at_beginning_of_month }
    let(:time2_ymd) { time2.strftime("%Y-%m-%d") }
    let(:time2_my) { time2.strftime("%B %Y") }

    let!(:meal) { create(:meal, :with_menu, title: "Yum", served_at: time + 9.hours, calendars: [calendar1]) }
    let!(:event1) do
      create(:event, calendar: calendar1, starts_at: time, ends_at: time + 1.hour, name: "Cal1 Event")
    end
    let!(:event2) do
      create(:event, calendar: calendar2, starts_at: time + 1.hour, ends_at: time + 2.hours,
        name: "Cal2 Event")
    end

    before do
      meal.build_events
      meal.save!
    end

    scenario "single calendar page" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_content("Yum")
      expect(page).to have_content("Cal1 Event")
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active") # week view is default
      find(".fc-next-button").click
      find(".fc-next-button").click
      expect(page).not_to have_content("Cal1 Event")
      find(".fc-month-button").click
      expect(page).to have_css(".fc-month-button.fc-state-active")

      expect_correct_permalink(cur_calendar_id: calendar1.id)

      # Sidebar calendar links carry the current view and date.
      click_link("Bar Room")
      expect(page).to have_css(".fc-month-button.fc-state-active")
      expect(page).to have_css(".fc-header-toolbar h2", text: time2_my)

      # Second link click — view and date still carry through from the URL.
      click_link("Foo Room")
      expect(page).to have_css(".fc-month-button.fc-state-active")
      expect(page).to have_css(".fc-header-toolbar h2", text: time2_my)
    end

    scenario "All link navigates to combined events page and carries view/date" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active")
      find(".fc-next-button").click
      find(".fc-month-button").click
      expect(page).to have_css(".fc-month-button.fc-state-active")

      # The All link gets QS params rewritten just like per-calendar links. The JS does this after
      # the view changes, so wait for it before reading the href.
      expect(page).to have_css("a.calendar-link[href*='view=month']", text: "All")
      all_href = find("a.calendar-link", text: "All")["href"]
      expect(all_href).to match(%r{/calendars/events})
      expect(all_href).to match(/[?&]view=month/)
      expect(all_href).to match(/[?&]date=\d{4}-\d{2}-\d{2}/)

      # Clicking it lands on the combined events page at the same position.
      click_link("All")
      expect(page).to have_title("Events & Reservations")
      expect(page).to have_css(".fc-month-button.fc-state-active")
    end

    scenario "meal link works" do
      visit(calendar_events_path(meals_calendar))
      click_on("Yum")
      expect(page).to have_title("Yum")
    end

    context "with a work shift on the My Jobs calendar" do
      let!(:jobs_calendar) { create(:my_jobs_calendar, name: "My Jobs") }
      let(:period) do
        create(:work_period, phase: "open", starts_on: Time.current.to_date - 30.days,
          ends_on: Time.current.to_date + 30.days)
      end
      let(:shift) do
        create(:work_job, period: period, title: "Dish Washing",
          shift_starts: [time], shift_ends: [time + 2.hours]).shifts.first
      end
      let!(:assignment) { create(:work_assignment, shift: shift, user: actor) }

      scenario "shift shows on the grid and links to its period-scoped page" do
        visit(calendar_events_path(jobs_calendar))
        click_on("Dish Washing")
        expect(page).to have_current_path(work_period_shift_path(period, shift))
      end
    end

    scenario "sidebar links stay clean on load (no date or view until user navigates)" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active")
      link_href = find("a", text: "Bar Room")["href"]
      expect(link_href).not_to match(/[?&]date=/)
      expect(link_href).not_to match(/[?&]view=/)
    end

    scenario "sidebar calendar list is exposed as a labeled landmark", js: false do
      calendar_group = create(:calendar_group, name: "Reservations")
      create(:calendar, name: "Study Room", group: calendar_group)

      visit(calendar_events_path(calendar1))
      expect_sidebar_calendar_list_landmark

      visit(calendars_events_path)
      expect_sidebar_calendar_list_landmark
    end

    scenario "URL stays clean on load; date appears after navigation, view only after view change" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active") # calendar fully loaded
      expect(current_url).not_to match(/[?&]view=/)
      expect(current_url).not_to match(/[?&]date=/)

      find(".fc-next-button").click
      expect(page).to have_current_path(/[?&]date=\d{4}-\d{2}-\d{2}/)
      expect(current_url).not_to match(/[?&]view=/) # view not added by next/prev

      find(".fc-month-button").click
      expect(page).to have_current_path(/[?&]view=month/)
      expect(page).to have_current_path(/[?&]date=\d{4}-\d{2}-\d{2}/)

      find(".fc-next-button").click
      expect(page).to have_current_path(/[?&]view=month/) # view persists after subsequent navigation
    end

    scenario "view param in URL on load carries through to sidebar links without any navigation" do
      # Loading with a permalink-style URL and clicking a sidebar link directly (no next/prev).
      visit(calendar_events_path(calendar1, view: "month", date: time2_ymd))
      expect(page).to have_css(".fc-month-button.fc-state-active")
      click_link("Bar Room")
      expect(page).to have_css(".fc-month-button.fc-state-active")
      expect(page).to have_css(".fc-header-toolbar h2", text: time2_my)

      # Second link click — view and date still carry via the URL params on the destination page.
      click_link("Foo Room")
      expect(page).to have_css(".fc-month-button.fc-state-active")
      expect(page).to have_css(".fc-header-toolbar h2", text: time2_my)
    end

    %w[week day].each do |view|
      scenario "early morning hours toggle retains focus and exposes state in #{view} view" do
        visit(calendar_events_path(calendar1, view: view))
        expect(page).to have_css(".fc-agenda#{view.capitalize}-view")

        button = find_button("Show early morning hours")
        expect(button["aria-expanded"]).to eq("false")
        expect(button["aria-controls"]).to eq("calendar")
        page.execute_script("arguments[0].focus()", button)
        button.send_keys(:enter)
        expect(page).to have_css(".early[aria-expanded=true]", text: "Hide early morning hours")
        expect(page).to have_css(".fc-time-grid .fc-slats tr[data-time='00:00:00']")
        expect(page.evaluate_script("document.activeElement.id")).to eq("early-hours-toggle")

        find_button("Hide early morning hours").send_keys(:space)
        expect(page).to have_css(".early[aria-expanded=false]", text: "Show early morning hours")
        expect(page).to have_no_css(".fc-time-grid .fc-slats tr[data-time='00:00:00']")
        expect(page.evaluate_script("document.activeElement.id")).to eq("early-hours-toggle")

        # Repeated activation keeps the same native button and focus.
        find_button("Show early morning hours").send_keys(:space)
        expect(page).to have_css(".early[aria-expanded=true]", text: "Hide early morning hours")
        expect(page.evaluate_script("document.activeElement.id")).to eq("early-hours-toggle")
        find_button("Hide early morning hours").send_keys(:enter)
        expect(page).to have_css(".early[aria-expanded=false]", text: "Show early morning hours")
        expect(page.evaluate_script("document.activeElement.id")).to eq("early-hours-toggle")
      end
    end

    scenario "early morning toggle updates URL and carries through sidebar links" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active")

      find("#early-hours-toggle").click
      expect(page).to have_current_path(/[?&]early=true/)

      # Toggling off removes the param.
      find("#early-hours-toggle").click
      expect(current_url).not_to match(/[?&]early=/)

      # Sidebar links carry the early param to the destination calendar.
      find("#early-hours-toggle").click
      expect(page).to have_current_path(/[?&]early=true/)
      click_link("Bar Room")
      expect(page).to have_css(".fc-agendaWeek-button.fc-state-active") # calendar loaded
      expect(current_url).to match(/[?&]early=true/)
      expect(page).to have_css(".early[aria-expanded=true]", text: "Hide early morning hours")
    end

    scenario "back button restores previous calendar position" do
      visit(calendar_events_path(calendar1))
      expect(page).to have_content("Cal1 Event") # event is on current week

      find(".fc-next-button").click
      expect(page).to have_current_path(/[?&]date=\d{4}-\d{2}-\d{2}/)
      expect(page).not_to have_content("Cal1 Event") # navigated away from event's week

      page.evaluate_script("window.history.back()")
      expect(page).to have_content("Cal1 Event") # calendar returned to event's week
    end

    describe "all events page" do
      let!(:community2) { create(:community) }

      scenario "URL stays clean on load; date appears after navigation, view only after view change" do
        visit(calendars_events_path)
        expect(page).to have_css(".fc-agendaWeek-button.fc-state-active")
        expect(current_url).not_to match(/[?&]view=/)
        expect(current_url).not_to match(/[?&]date=/)

        find(".fc-next-button").click
        expect(page).to have_current_path(/[?&]date=\d{4}-\d{2}-\d{2}/)
        expect(current_url).not_to match(/[?&]view=/) # view not added by next/prev

        find(".fc-month-button").click
        expect(page).to have_current_path(/[?&]view=month/)
        expect(page).to have_current_path(/[?&]date=\d{4}-\d{2}-\d{2}/)
      end

      scenario "permalink" do
        visit(calendars_events_path)
        expect(page).to have_title("Events & Reservations")
        find(".fc-next-button").click
        find(".fc-next-button").click
        find(".fc-month-button").click
        expect_correct_permalink(cur_calendar_id: nil)
      end

      scenario "checkboxes, selection load and save" do
        visit(calendars_events_path)
        expect_selected(cal1: true, cal2: false) # Cal 1 sel'd by default

        uncheck("Foo Room")
        expect_selected(cal1: false, cal2: false)

        check("Bar Room")
        expect_selected(cal1: false, cal2: true)

        visit(calendar_events_path(calendar1)) # Leave page
        expect(page).to have_title("Foo Room")

        visit(calendars_events_path) # Return, saved selection reloaded
        expect_selected(cal1: false, cal2: true)
      end

      scenario "community lens" do
        visit(calendars_events_path)
        expect(page).to have_echoed_url(%r{https?://#{Defaults.community.subdomain}\.})
        select_lens(:community, community2.name)
        expect(page).to have_echoed_url(%r{https?://#{community2.subdomain}\.})
      end
    end

    context "with default calendar view" do
      let!(:calendar3) { create(:calendar, name: "Baz Room", default_calendar_view: "month") }

      scenario "default calendar view is always used on load" do
        visit(calendar_events_path(calendar3))
        expect(page).to have_css(".fc-month-button.fc-state-active")
        find(".fc-agendaWeek-button").click
        click_link("Events")
        click_link("Baz Room")
        expect(page).to have_title("Baz Room")
        expect(page).to have_css(".fc-month-button.fc-state-active")
      end

      scenario "a previous visit with a view param does not override default_calendar_view" do
        # Visiting with ?view=week stores the value in the lens session.
        visit(calendar_events_path(calendar3, view: "week"))
        expect(page).to have_css(".fc-agendaWeek-button.fc-state-active")

        # A subsequent clean load must use default_calendar_view, not the stale session value.
        visit(calendar_events_path(calendar3))
        expect(page).to have_css(".fc-month-button.fc-state-active")
      end
    end
  end

  describe "all day events row" do
    let(:calendar) { create(:calendar) }

    context "with a calendar that supports them" do
      scenario do
        visit(calendar_events_path(calendar))
        expect(page).to have_content("All Day")

        find(".fc-day-grid td[data-date=\"#{Time.current.to_fs(:no_time)}\"]").click
        expect(page).to have_content(/Create event on #{I18n.l(Time.current, format: :wday_no_year_no_time)}/)
      end
    end

    context "with a calendar that doesn't support them" do
      let!(:protocol) { create(:calendar_protocol, calendars: [calendar], fixed_start_time: "8:00am") }

      scenario do
        visit(calendar_events_path(calendar))
        expect(page).not_to have_content("All Day")
      end
    end
  end

  describe "calendar view switching" do
    let(:calendar) { create(:calendar) }

    scenario "renders week, day, and month grids after keyboard view changes" do
      visit(calendar_events_path(calendar))

      expect(page).to have_css(".fc-agendaWeek-view .fc-time-grid")
      wait_for_calendar_events
      find(".fc-agendaWeek-button").send_keys(:enter)
      expect_active_gridcell(".fc-agendaWeek-view .fc-day[data-date][tabindex='0']")

      find(".fc-agendaDay-button").send_keys(:enter)
      expect(page).to have_css(".fc-agendaDay-view .fc-time-grid")
      expect_active_gridcell(".fc-agendaDay-view .fc-day[data-date][tabindex='0']")
      wait_for_calendar_events

      find(".fc-month-button").send_keys(:enter)
      expect(page).to have_css(".fc-month-view .fc-bg .fc-day[data-date]")
      expect_active_gridcell(".fc-month-view .fc-day[data-date][tabindex='0']")
      wait_for_calendar_events

      find(".fc-agendaWeek-button").send_keys(:enter)
      expect(page).to have_css(".fc-agendaWeek-view .fc-time-grid")
      expect_active_gridcell(".fc-agendaWeek-view .fc-day[data-date][tabindex='0']")
    end

    # A person's key press has a pause between keydown and the keypress/keyup that clicks the
    # button. Focus used to move into the grid on keydown, so the rest of the key press went to
    # the grid and the view never changed.
    scenario "view buttons work when the key press is slow" do
      visit(calendar_events_path(calendar))
      expect(page).to have_css(".fc-agendaWeek-view .fc-time-grid")
      wait_for_calendar_events

      press_key_slowly(".fc-agendaDay-button", :enter)
      expect(page).to have_css(".fc-agendaDay-view .fc-time-grid")
      expect_active_gridcell(".fc-agendaDay-view .fc-day[data-date][tabindex='0']")

      press_key_slowly(".fc-month-button", :space)
      expect(page).to have_css(".fc-month-view .fc-bg .fc-day[data-date]")
      expect_active_gridcell(".fc-month-view .fc-day[data-date][tabindex='0']")
    end

    scenario "tab reviews current week events from an empty all-day cell",
      browser_timezone: true do
      date = Date.new(2026, 9, 1)
      create(:event, calendar: calendar, name: "First Wednesday Event", all_day: true,
        starts_at: date.next_day.in_time_zone, ends_at: date.next_day.end_of_day)
      create(:event, calendar: calendar, name: "Second Wednesday Event", all_day: true,
        starts_at: date.next_day.in_time_zone, ends_at: date.next_day.end_of_day)
      visit(calendar_events_path(calendar, view: "week", date: date.to_fs(:no_time)))
      wait_for_calendar_events("First Wednesday Event", "Second Wednesday Event")

      find(".fc-agendaWeek-button").send_keys(:enter)
      expect_active_gridcell(".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date][tabindex='0']")
      active_cell_selector = page.evaluate_script(<<~JS)
        (() => {
          const cell = document.activeElement;
          return `.fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day` +
            `[data-date='${cell.getAttribute("data-date")}']`;
        })()
      JS
      expect(page).to have_css("#{active_cell_selector}[aria-controls]")

      find("#{active_cell_selector}:focus").send_keys(:tab)
      expect(page).to have_css(".fc-event:focus", text: "First Wednesday Event")

      find(".fc-event:focus").send_keys([:shift, :tab])
      expect_active_gridcell("#{active_cell_selector}[tabindex='0']")
    end
  end

  describe "calendar grid accessibility states" do
    let(:calendar) { create(:calendar) }

    before(:each, browser_timezone: true) do
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "America/New_York")
    end

    after(:each, browser_timezone: true) do
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "")
    end

    scenario "announces month changes in a live region" do
      visit(calendar_events_path(calendar))
      find(".fc-month-button").click

      expect(page).to have_css(
        "#calendar-live-region[aria-live='polite'][aria-atomic='true']",
        visible: false
      )

      next_month = Time.zone.today.next_month.strftime("%B %Y")
      find(".fc-next-button").click
      expect(page).to have_css(
        "#calendar-live-region",
        text: "Calendar now showing #{next_month}",
        visible: false
      )
    end

    scenario "announces empty week and month views in a live region" do
      visit(calendar_events_path(calendar))

      expect(page).to have_css("#calendar-live-region", text: "No events this week", visible: false)

      find(".fc-agendaDay-button").click
      expect(page).to have_css("#calendar-live-region", text: "", visible: false)

      find(".fc-month-button").click
      expect(page).to have_css("#calendar-live-region", text: "No events this month", visible: false)
    end

    scenario "announces event counts for views and focused day cells" do
      today = Time.zone.today
      create(:event, calendar: calendar, all_day: true, starts_at: today.in_time_zone,
        ends_at: today.in_time_zone + 1.day - 1.second)

      visit(calendar_events_path(calendar))

      week_today_label = expected_date_label(today, prefix: "All Day", count: "1 event")
      month_today_label = expected_date_label(today, count: "1 event")

      expect(page).to have_css("#calendar-live-region", text: "1 event this week", visible: false)
      expect(page).to have_css(
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{today.to_fs(:no_time)}']" \
        "[aria-label='#{week_today_label}']"
      )

      find(".fc-month-button").click
      expect(page).to have_css("#calendar-live-region", text: "1 event this month", visible: false)
      expect(page).to have_css(
        ".fc-month-view .fc-bg .fc-day[data-date='#{today.to_fs(:no_time)}']" \
        "[aria-label='#{month_today_label}']"
      )
    end

    scenario "announces event navigation instructions when entering each grid view" do
      visit(calendar_events_path(calendar))

      expect(page).to have_css(
        ".fc-agendaWeek-view[role='grid'][aria-label*='#{event_navigation_instructions}']"
      )

      find(".fc-month-button").click
      expect(page).to have_css(
        ".fc-month-view[role='grid']" \
        "[aria-label='Month calendar. #{event_navigation_instructions}']"
      )
    end

    scenario "reviews current month events from an empty date and returns to that month cell" do
      event_date = Time.zone.today.next_day
      create(:event, calendar: calendar, name: "Board Social", all_day: true,
        starts_at: event_date.in_time_zone, ends_at: event_date.end_of_day)

      visit(calendar_events_path(calendar))
      wait_for_calendar_events
      find(".fc-month-button").click
      expect(page).to have_css(".fc-month-view")
      wait_for_calendar_events("Board Social")

      empty_cell = month_day_cell_selector(Time.zone.today)
      page.execute_script("document.querySelector(#{empty_cell.to_json}).focus()")
      find(empty_cell).send_keys(:tab)
      expect(page).to have_css(".fc-event:focus", text: "Board Social")
      find(".fc-event:focus").send_keys(:escape)
      event_cell = month_day_cell_selector(event_date)
      expect_active_gridcell("#{event_cell}[tabindex='0']")

      page.execute_script("document.querySelector(#{event_cell.to_json}).focus()")
      expect(page).to have_css("#{event_cell}[aria-controls]")
      find(event_cell).send_keys(:tab)

      expect(page).to have_css(
        ".fc-event:focus[data-fc-a11y-primary='true'][aria-keyshortcuts~='Escape']",
        text: "Board Social"
      )
      focused_label = page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      expect(focused_label).to include("Board Social", "All-day event", accessible_date(event_date))

      find(".fc-event:focus").send_keys(:escape)
      expect_active_gridcell("#{event_cell}[tabindex='0']")
    end

    scenario "reviews multiple timed events for a slot and returns without losing the slot" do
      event_date = Time.zone.today
      starts_at = event_date.in_time_zone + 9.hours
      create(:event, calendar: calendar, name: "First Meeting",
        starts_at: starts_at, ends_at: starts_at + 1.hour)
      create(:event, calendar: calendar, name: "Second Meeting",
        starts_at: starts_at + 15.minutes, ends_at: starts_at + 75.minutes)

      visit(calendar_events_path(calendar))
      wait_for_calendar_events("First Meeting", "Second Meeting")

      slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot" \
        "[data-date='#{event_date.to_fs(:no_time)}'][data-time='09:00:00']"
      page.execute_script("document.querySelector(#{slot_selector.to_json}).focus()")
      expect(page).to have_css("#{slot_selector}[aria-controls]")
      find(slot_selector).send_keys(:tab)

      first_label = page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      expect(first_label).to include("Timed event", accessible_date(event_date), "9 AM")
      page.execute_script(<<~JS)
        window.calendarGridAccessibilityMutationCount = 0;
        window.calendarGridAccessibilityMutationObserver = new MutationObserver((mutations) => {
          window.calendarGridAccessibilityMutationCount += mutations.length;
        });
        window.calendarGridAccessibilityMutationObserver.observe(
          document.querySelector("#calendar"),
          {
            attributes: true,
            subtree: true,
            attributeFilter: [
              "aria-current",
              "aria-hidden",
              "aria-selected",
              "class",
              "role",
              "tabindex"
            ]
          }
        );
      JS

      find(".fc-event:focus").send_keys(:tab)
      second_label = page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      expect([first_label, second_label].join(" ")).to include("First Meeting", "Second Meeting")
      expect(second_label).not_to eq(first_label)
      expect(page.evaluate_script("window.calendarGridAccessibilityMutationCount")).to eq(0)

      find(".fc-event:focus").send_keys(:escape)
      expect_active_gridcell("#{slot_selector}[tabindex='0']")
    end

    scenario "labels all-day and multi-day events once in keyboard navigation" do
      event_date = Time.zone.today
      create(:event, calendar: calendar, name: "Holiday", all_day: true,
        starts_at: event_date.in_time_zone, ends_at: event_date.end_of_day)
      create(:event, calendar: calendar, name: "Long Retreat", all_day: true,
        starts_at: event_date.in_time_zone, ends_at: (event_date + 10.days).end_of_day)

      visit(calendar_events_path(calendar, view: "month", date: event_date.to_fs(:no_time)))
      wait_for_calendar_events("Holiday", "Long Retreat")

      holiday_label = find(".fc-event", text: "Holiday")["aria-label"]
      expect(holiday_label).to include("All-day event on #{accessible_date(event_date)}")

      retreat_events = all(".fc-event", text: "Long Retreat")
      expect(retreat_events.size).to be > 1
      expect(page).to have_css(
        ".fc-event[data-fc-a11y-primary='true'][tabindex='0']",
        text: "Long Retreat",
        count: 1
      )
      expect(page).to have_css(
        ".fc-event[data-fc-a11y-primary='false'][tabindex='-1']",
        text: "Long Retreat",
        minimum: 1
      )
      expect(retreat_events.first["aria-label"]).to include(
        "Multi-day all-day event from #{accessible_date(event_date)} through " \
        "#{accessible_date(event_date + 10.days)}"
      )

      event_cell = month_day_cell_selector(event_date)
      page.execute_script("document.querySelector(#{event_cell.to_json}).focus()")
      find(event_cell).send_keys(:tab)
      focused_labels = [page.evaluate_script("document.activeElement.getAttribute('aria-label')")]
      find(".fc-event:focus").send_keys(:tab)
      focused_labels << page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      expect(focused_labels.join(" ")).to include("Holiday", "Long Retreat")
      find(".fc-event:focus").send_keys(:escape)
      expect_active_gridcell("#{event_cell}[tabindex='0']")
    end

    scenario "reviews all current month events beside the selected date", browser_timezone: true do
      date = Date.new(2026, 7, 31)
      %w[Bertie Lou Third].each do |name|
        create(:event, calendar: calendar, name: name, all_day: true,
          starts_at: date.in_time_zone, ends_at: date.end_of_day)
      end
      create(:event, calendar: calendar, name: "Izzy", all_day: true,
        starts_at: date.next_day.in_time_zone, ends_at: date.next_day.end_of_day)
      visit(calendar_events_path(calendar, view: "month", date: date.to_fs(:no_time)))
      wait_for_calendar_events("Bertie", "Lou", "Third", "Izzy")

      cell = month_day_cell_selector(date)
      page.execute_script("document.querySelector(#{cell.to_json}).focus()")
      find(cell).send_keys(:tab)
      names = []
      4.times do |index|
        names << page.evaluate_script("document.activeElement.textContent")
        find(".fc-event:focus").send_keys(:tab) if index < 3
      end
      expect(names.map(&:strip)).to contain_exactly("Bertie", "Lou", "Third", "Izzy")
      find(".fc-event:focus").send_keys([:shift, :tab])
      find(".fc-event:focus").send_keys([:shift, :tab])
      find(".fc-event:focus").send_keys([:shift, :tab])
      find(".fc-event:focus").send_keys([:shift, :tab])
      expect_active_gridcell("#{cell}[tabindex='0']")
      find(cell).send_keys(:tab)
      4.times { find(".fc-event:focus").send_keys(:tab) }
      expect(page).to have_css(
        "#calendar-live-region",
        text: "No more events in this view. Press Tab again to leave the calendar.",
        visible: false
      )
      expect(page).to have_css(".fc-event:focus", text: "Izzy")
      find(".fc-event:focus").send_keys(:tab)
      expect(page.evaluate_script("!document.querySelector('#calendar').contains(document.activeElement)"))
        .to eq(true)
    end

    scenario "reviews all current week events from its all-day cell", browser_timezone: true do
      date = Date.new(2026, 9, 1)
      create(:event, calendar: calendar, name: "TEST",
        starts_at: date.in_time_zone + 8.hours + 30.minutes, ends_at: date.in_time_zone + 9.hours)
      create(:event, calendar: calendar, name: "Test 2",
        starts_at: date.in_time_zone + 8.hours, ends_at: date.in_time_zone + 9.hours)
      create(:event, calendar: calendar, name: "Tuesday all-day", all_day: true,
        starts_at: date.in_time_zone, ends_at: date.end_of_day)
      create(:event, calendar: calendar, name: "CONFERENCE", all_day: true,
        starts_at: date.next_day.in_time_zone, ends_at: (date + 4.days).end_of_day)
      visit(calendar_events_path(calendar, view: "week", date: date.to_fs(:no_time)))
      wait_for_calendar_events("TEST", "Test 2", "Tuesday all-day", "CONFERENCE")

      cell = ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{date.to_fs(:no_time)}']"
      conference_cell =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day" \
        "[data-date='#{date.next_day.to_fs(:no_time)}']"
      page.execute_script("document.querySelector(#{cell.to_json}).focus()")
      find(cell).send_keys(:tab)
      labels = [page.evaluate_script("document.activeElement.getAttribute('aria-label')")]
      3.times do
        find(".fc-event:focus").send_keys(:tab)
        labels << page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      end
      expect(labels.join(" ")).to include("TEST", "Test 2", "Tuesday all-day", "CONFERENCE")
      find(".fc-event:focus").send_keys(:tab)
      expect(page).to have_css(
        "#calendar-live-region",
        text: "No more events in this view. Press Tab again to leave the calendar.",
        visible: false
      )
      expect(page).to have_css(".fc-event:focus", text: "CONFERENCE")
      find(".fc-event:focus").send_keys(:tab)
      expect(page).to have_css("#permalink:focus")
      find("#permalink:focus").send_keys([:shift, :tab])
      expect(page).to have_css(".fc-event:focus", text: "CONFERENCE")
      conference_label = page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      expect(conference_label).to include(
        "Press Escape to return to All Day, #{accessible_date(date.next_day)}"
      )
      find(".fc-event:focus").send_keys(:escape)
      expect_active_gridcell("#{conference_cell}[tabindex='0']")
      find(conference_cell).send_keys([:alt, :arrow_down])
      expect(page).to have_css(".fc-event:focus", text: "CONFERENCE")
    end

    scenario "reviews only focused day events with alt down", browser_timezone: true do
      date = Date.new(2026, 9, 1)
      create(:event, calendar: calendar, name: "TEST",
        starts_at: date.in_time_zone + 8.hours + 30.minutes, ends_at: date.in_time_zone + 9.hours)
      create(:event, calendar: calendar, name: "Test 2",
        starts_at: date.in_time_zone + 8.hours, ends_at: date.in_time_zone + 9.hours)
      create(:event, calendar: calendar, name: "Tuesday all-day", all_day: true,
        starts_at: date.in_time_zone, ends_at: date.end_of_day)
      create(:event, calendar: calendar, name: "CONFERENCE", all_day: true,
        starts_at: date.next_day.in_time_zone, ends_at: (date + 4.days).end_of_day)
      visit(calendar_events_path(calendar, view: "week", date: date.to_fs(:no_time)))
      wait_for_calendar_events("TEST", "Test 2", "Tuesday all-day", "CONFERENCE")

      cell = ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{date.to_fs(:no_time)}']"
      page.execute_script("document.querySelector(#{cell.to_json}).focus()")
      find(cell).send_keys([:alt, :arrow_down])
      labels = [page.evaluate_script("document.activeElement.getAttribute('aria-label')")]
      2.times do
        find(".fc-event:focus").send_keys(:tab)
        labels << page.evaluate_script("document.activeElement.getAttribute('aria-label')")
      end
      expect(labels.join(" ")).to include("TEST", "Test 2", "Tuesday all-day")
      expect(labels.join(" ")).not_to include("CONFERENCE")
      3.times { find(".fc-event:focus").send_keys([:shift, :tab]) }
      expect_active_gridcell("#{cell}[tabindex='0']")
    end

    scenario "reaches visible overnight continuations at midnight and clipped six AM", browser_timezone: true do
      date = Date.new(2026, 10, 2)
      create(:event, calendar: calendar, name: "24 hr Progressive Dinner",
        starts_at: date.in_time_zone + 6.hours, ends_at: date.next_day.in_time_zone + 7.hours)
      visit(calendar_events_path(calendar, view: "week", date: date.to_fs(:no_time)))
      wait_for_calendar_events("24 hr Progressive Dinner")

      ["06:00:00", "00:00:00"].each do |time|
        find(".early").click if time == "00:00:00"
        slot = ".fc-agendaWeek-view .fc-gather-time-slot" \
          "[data-date='#{date.next_day.to_fs(:no_time)}'][data-time='#{time}']"
        page.execute_script("document.querySelector(#{slot.to_json}).focus()")
        expect(page).to have_css("#{slot}[aria-controls]")
        find(slot).send_keys([:alt, :arrow_down])
        expect(page).to have_css(".fc-event:focus", text: "24 hr Progressive Dinner")
        label = page.evaluate_script("document.activeElement.getAttribute('aria-label')")
        expect(label).to include("Multi-day timed event",
          accessible_date(date), accessible_date(date.next_day))
        expect(label).to include("Press Escape to return to #{accessible_date(date.next_day)}")
        find(".fc-event:focus").send_keys(:escape)
        expect_active_gridcell("#{slot}[tabindex='0']")
        find(slot).send_keys(:tab)
        find(".fc-event:focus").send_keys([:shift, :tab])
        expect_active_gridcell("#{slot}[tabindex='0']")
        find(slot).send_keys(:tab)
        find(".fc-event:focus").send_keys(:tab)
        expect(page).to have_css(
          "#calendar-live-region",
          text: "No more events in this view. Press Tab again to leave the calendar.",
          visible: false
        )
        expect(page).to have_css(".fc-event:focus", text: "24 hr Progressive Dinner")
        find(".fc-event:focus").send_keys(:tab)
        expect(page.evaluate_script("!document.querySelector('#calendar').contains(document.activeElement)"))
          .to eq(true)
      end
    end

    scenario "supports keyboard navigation and labels for day and week time slots" do
      visit(calendar_events_path(calendar))
      wait_for_calendar_events

      today = Time.zone.today
      today_date = today.to_fs(:no_time)
      current_week_other_day = today.wday.zero? ? today + 1.day : today - 1.day
      current_week_other_date = current_week_other_day.to_fs(:no_time)
      all_day_selector =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{today_date}']"
      current_week_all_day_selector =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{current_week_other_date}']"
      first_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot[data-date='#{today_date}'][data-time='06:00:00']"
      current_week_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot" \
        "[data-date='#{current_week_other_date}'][data-time='06:00:00']"

      all_day_label = expected_date_label(today, prefix: "All Day", include_week_context: true)
      current_week_all_day_label =
        expected_date_label(current_week_other_day, prefix: "All Day", include_week_context: true)
      first_slot_label = expected_time_slot_label(today, "06:00:00", include_week_context: true)
      current_week_slot_label =
        expected_time_slot_label(current_week_other_day, "06:00:00", include_week_context: true)

      expect(page).to have_css("#{all_day_selector}[aria-label='#{all_day_label}']")
      expect(page).to have_css("#{current_week_all_day_selector}[aria-label='#{current_week_all_day_label}']")
      expect(page).to have_css("#{first_slot_selector}[aria-label='#{first_slot_label}']")
      expect(page).to have_css("#{current_week_slot_selector}[aria-label='#{current_week_slot_label}']")
      week_grid_label = expected_grid_label(".fc-agendaWeek-view", "Week calendar")
      expect(page).to have_css(
        ".fc-agendaWeek-view[role='grid'][aria-label='#{week_grid_label}']"
      )
      expect(page).to have_no_css(".fc-agendaWeek-view .fc-time-grid[role='grid']")
      expect(page).to have_no_css(".fc-agendaWeek-view .fc-time-grid .fc-bg .fc-day[aria-label]")
      expect(page).to have_css("#{first_slot_selector}[aria-hidden='true']")
      expect(page).to have_css(".fc-agendaWeek-view .fc-slats[aria-hidden='true']")

      find("#{all_day_selector}[tabindex='0']").send_keys(:tab)
      tab_target = page.evaluate_script(<<~JS)
        (() => {
          const el = document.activeElement;
          if (!el || el === document.body) {
            return {ok: true, reason: "body"};
          }
          const role = el.getAttribute("role");
          const label = el.getAttribute("aria-label") || el.getAttribute("aria-labelledby");
          const inUnlabeledGrid = role === "grid" && !label;
          const isTimeGridChrome = !!(el.closest && el.closest(".fc-time-grid") &&
            !el.classList.contains("fc-gather-time-slot") && !el.classList.contains("fc-event"));
          return {
            ok: !inUnlabeledGrid && !isTimeGridChrome,
            role,
            label,
            className: el.className,
            id: el.id
          };
        })()
      JS
      expect(tab_target["ok"]).to eq(true),
        "Tab from all-day landed on unlabeled calendar chrome: #{tab_target.inspect}"

      find("#{all_day_selector}[tabindex='0']").send_keys(:arrow_down)
      expect_active_gridcell("#{first_slot_selector}[tabindex='0']")
      expect(page).to have_css(
        "#{first_slot_selector}[role='button']:not([aria-hidden='true'])"
      )
      expect(page).to have_no_css("#{first_slot_selector}[aria-selected]")
      expect(page).to have_no_css("#{first_slot_selector}[aria-describedby]")
      expect(page).to have_css(
        ".fc-agendaWeek-view .fc-gather-time-slot[data-time='06:30:00'][aria-hidden='true']",
        minimum: 1
      )
      expect(page).to have_no_css(
        ".fc-agendaWeek-view .fc-gather-time-slot[aria-selected='false']"
      )

      find(first_slot_selector).send_keys(:arrow_down)
      half_hour_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot[data-date='#{today_date}']" \
        "[data-time='06:30:00']"
      expect_active_gridcell("#{half_hour_selector}[tabindex='0']")
      half_hour_label = expected_time_slot_label(today, "06:30:00", include_week_context: true)
      expect(page).to have_css("#{half_hour_selector}[aria-label='#{half_hour_label}']")

      find(half_hour_selector).send_keys(:arrow_up)
      expect_active_gridcell(
        "#{first_slot_selector}[role='button'][tabindex='0']:not([aria-hidden='true'])"
      )
      expect(page).to have_css("#{half_hour_selector}[aria-hidden='true']:not([role])")

      find(first_slot_selector).send_keys(:arrow_up)
      expect_active_gridcell("#{all_day_selector}[tabindex='0']")

      find("#{all_day_selector}[tabindex='0']").send_keys(:arrow_down)
      move = page.evaluate_script(<<~JS)
        (() => {
          const current = document.querySelector(#{first_slot_selector.to_json});
          const currentDate = current.getAttribute("data-date");
          const slots = Array.from(
            document.querySelectorAll(
              ".fc-agendaWeek-view .fc-gather-time-slot[data-time='06:00:00']"
            )
          );
          const next = slots.find((slot) => slot.getAttribute("data-date") > currentDate);
          if (next) {
            return {date: next.getAttribute("data-date"), key: "ArrowRight"};
          }
          const prev = [...slots].reverse()
            .find((slot) => slot.getAttribute("data-date") < currentDate);
          return prev && {date: prev.getAttribute("data-date"), key: "ArrowLeft"};
        })()
      JS
      expect(move).to be_present
      find(first_slot_selector).send_keys(move["key"] == "ArrowRight" ? :arrow_right : :arrow_left)
      adjacent_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot[data-date='#{move['date']}']" \
        "[data-time='06:00:00']"
      expect_active_gridcell("#{adjacent_slot_selector}[tabindex='0']")

      find(adjacent_slot_selector).send_keys(:enter)
      expect(page).to have_content(/Create event on.+6:00 am to 6:30 am/i)
      expect(page).to have_css(
        "#create-confirm-modal[role='dialog'][aria-modal='true']" \
        "[aria-labelledby='create-confirm-modal-title']"
      )
      expect(page).to have_css("#create-confirm-modal-title", text: "Create Event?")
      expect(page).to have_css("#create-confirm-modal .btn-default:focus", text: "Cancel")
      expect(page).to have_css(".fc-helper-container .fc-event")

      find("#create-confirm-modal .btn-default").send_keys(:escape)
      expect(page).to have_no_css(".modal.in")
      expect(page).to have_no_css(".fc-helper-container .fc-event")
      expect_active_gridcell("#{adjacent_slot_selector}[tabindex='0']")
      find(".fc-today-button").click
      find(".fc-agendaDay-button").click
      expect(page).to have_css(".fc-agendaDay-view .fc-time-grid")

      day_all_day_selector =
        ".fc-agendaDay-view .fc-day-grid .fc-bg .fc-day[data-date='#{today_date}']"
      day_first_slot_selector =
        ".fc-agendaDay-view .fc-gather-time-slot[data-date='#{today_date}'][data-time='06:00:00']"
      day_all_day_label = expected_date_label(today, prefix: "All Day", include_week_context: true)
      day_first_slot_label = expected_time_slot_label(today, "06:00:00", include_week_context: true)

      expect(page).to have_css("#{day_all_day_selector}[aria-label='#{day_all_day_label}']")
      expect(page).to have_css("#{day_first_slot_selector}[aria-label='#{day_first_slot_label}']")
      day_grid_label = expected_grid_label(".fc-agendaDay-view", "Day calendar")
      expect(page).to have_css(".fc-agendaDay-view[role='grid'][aria-label='#{day_grid_label}']")

      find(day_all_day_selector).send_keys(:arrow_down)
      expect_active_gridcell("#{day_first_slot_selector}[tabindex='0']")

      find("#early-hours-toggle").click
      midnight_slot_selector =
        ".fc-agendaDay-view .fc-gather-time-slot[data-date='#{today_date}'][data-time='00:00:00']"
      expect(page).to have_css(".fc-agendaDay-view .fc-divider[aria-hidden='true']", visible: false)
      page.execute_script("document.querySelector(#{midnight_slot_selector.to_json}).focus()")
      expect_active_gridcell("#{midnight_slot_selector}[role='button'][tabindex='0']")
      expect(page).to have_no_css("#{midnight_slot_selector}[aria-selected]")
      find(midnight_slot_selector).send_keys(:arrow_up)
      expect_active_gridcell("#{day_all_day_selector}[tabindex='0']")
    end

    scenario "preserves the focused time slot when arrow navigation crosses weeks" do
      visit(calendar_events_path(calendar))

      # Work out the last day of the displayed week rather than reading it back out of the grid.
      # The time slots are injected by our own JS after FullCalendar renders, and they're rebuilt
      # from scratch on each render, so a handle on one of them can go stale under us and hand back
      # a nil date. Waiting for the specific slot we're about to focus is both safer and a clearer
      # failure if the grid never arrives.
      last_date = Time.zone.today.end_of_week(:sunday)
      first_new_week_date = last_date.next_day
      second_new_week_date = first_new_week_date.next_day
      last_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot" \
        "[data-date='#{last_date.to_fs(:no_time)}'][data-time='06:00:00']"
      first_new_week_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot" \
        "[data-date='#{first_new_week_date.to_fs(:no_time)}'][data-time='06:00:00']"
      second_new_week_slot_selector =
        ".fc-agendaWeek-view .fc-gather-time-slot" \
        "[data-date='#{second_new_week_date.to_fs(:no_time)}'][data-time='06:00:00']"

      expect(page).to have_css(last_slot_selector)
      # Record the slot that actually receives the keypress rather than grabbing one up front: the
      # initial events load can land after the grid first renders and rebuild every slot, which
      # would leave an earlier handle pointing at a detached node.
      page.execute_script(<<~JS)
        document.addEventListener("keydown", (e) => { window.calendarFocusedSlot = e.target; },
          {capture: true, once: true});
      JS
      find(last_slot_selector).send_keys(:arrow_right)

      expect_active_gridcell("#{first_new_week_slot_selector}[tabindex='0']")
      first_new_week_label =
        expected_time_slot_label(first_new_week_date, "06:00:00", include_week_context: true)
      expect(page).to have_css(
        "#{first_new_week_slot_selector}[aria-label='#{first_new_week_label}']"
      )
      expect(page).to have_css(
        "#calendar-grid-focus-live-region[aria-live='assertive'][aria-atomic='true']",
        text: first_new_week_label,
        visible: false
      )
      expect(page.evaluate_script(
        "window.calendarFocusedSlot === document.activeElement"
      )).to eq(true)

      find(first_new_week_slot_selector).send_keys(:arrow_right)
      expect_active_gridcell("#{second_new_week_slot_selector}[tabindex='0']")
    end

    scenario "preserves the focused all-day cell when arrow navigation crosses weeks" do
      visit(calendar_events_path(calendar))

      # Derive the last day of the week and wait for its cell, as above.
      last_date = Time.zone.today.end_of_week(:sunday)
      first_new_week_date = last_date.next_day
      second_new_week_date = first_new_week_date.next_day
      last_cell_selector =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day[data-date='#{last_date.to_fs(:no_time)}']"
      first_new_week_cell_selector =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day" \
        "[data-date='#{first_new_week_date.to_fs(:no_time)}']"
      second_new_week_cell_selector =
        ".fc-agendaWeek-view .fc-day-grid .fc-bg .fc-day" \
        "[data-date='#{second_new_week_date.to_fs(:no_time)}']"

      expect(page).to have_css(last_cell_selector)
      page.execute_script(<<~JS)
        window.calendarFocusedAllDayCell = document.querySelector(#{last_cell_selector.to_json});
        window.calendarFocusedAllDayCell.focus();
      JS
      find(last_cell_selector).send_keys(:arrow_right)

      expect_active_gridcell("#{first_new_week_cell_selector}[tabindex='0']")
      first_new_week_label =
        expected_date_label(
          first_new_week_date,
          prefix: "All Day",
          count: nil,
          include_week_context: true
        )
      expect(page).to have_css(
        "#{first_new_week_cell_selector}[aria-label='#{first_new_week_label}']"
      )
      expect(page).to have_css(
        "#calendar-grid-focus-live-region[aria-live='assertive'][aria-atomic='true']",
        text: first_new_week_label,
        visible: false
      )
      expect(page.evaluate_script(
        "window.calendarFocusedAllDayCell === document.activeElement"
      )).to eq(true)

      find(first_new_week_cell_selector).send_keys(:arrow_right)
      expect_active_gridcell("#{second_new_week_cell_selector}[tabindex='0']")
    end

    scenario "exposes selected, active, and today states on date cells" do
      visit(calendar_events_path(calendar))
      find(".fc-month-button").click

      today = Time.zone.today
      today_date = today.to_fs(:no_time)
      today_label = expected_date_label(today)
      selected_cell_selector =
        ".fc-month-view .fc-bg .fc-day[data-date][tabindex='0'][aria-selected='true']"

      expect(page).to have_css(".fc-month-view .fc-day[data-date='#{today_date}'][aria-current='date']")
      expect(page).to have_css(
        ".fc-month-view .fc-bg .fc-day[data-date='#{today_date}'][aria-label='#{today_label}']"
      )
      expect(page).to have_css(selected_cell_selector, count: 1)

      selected_date_before_click = find(selected_cell_selector)["data-date"]
      target_date = page.evaluate_script(<<~JS)
        (() => {
          const cells = Array.from(document.querySelectorAll(".fc-month-view .fc-bg .fc-day[data-date]"))
            .filter(cell => cell.offsetParent !== null);
          const selectedIndex = cells.findIndex(cell => cell.getAttribute("aria-selected") === "true");
          const selectedDate = cells[selectedIndex].getAttribute("data-date");
          const target = cells.find((cell, index) => {
            return index > selectedIndex && cell.getAttribute("data-date") !== selectedDate;
          }) || cells.find((cell) => cell.getAttribute("data-date") !== selectedDate);

          return target && target.getAttribute("data-date");
        })()
      JS
      expect(target_date).not_to eq(selected_date_before_click)
      find(selected_cell_selector).send_keys(:arrow_right)

      expect(page).to have_no_css(
        ".fc-month-view .fc-day[data-date='#{selected_date_before_click}'][aria-selected='true']"
      )
      expect(page).to have_css(".fc-month-view .fc-day[data-date='#{target_date}'][aria-selected='true']")
      expect(page).to have_css(
        ".fc-month-view .fc-bg .fc-day[data-date][tabindex='0'][aria-selected='true'].fc-gather-grid-active",
        count: 1
      )
      target_label = page.evaluate_script(
        "`${moment('#{target_date}', 'YYYY-MM-DD').format('dddd, MMMM D, YYYY')}, No events`"
      )
      expect(page).to have_css(
        ".fc-month-view .fc-bg .fc-day[data-date='#{target_date}']" \
        "[aria-label='#{target_label}'][tabindex='0']"
      )
      expect(page).to have_css(".fc-month-view .fc-day[data-date='#{today_date}'][aria-current='date']")
      expect(page).to have_css(".fc-month-view .fc-day[data-date][aria-selected='true']", count: 1)

      next_month_date = today.next_month.beginning_of_month.to_fs(:no_time)
      page.execute_script("$('#calendar').fullCalendar('next')")
      expect(page).to have_css(".fc-month-view .fc-bg .fc-day[data-date='#{next_month_date}'][aria-label]")
      expect(page).to have_css(".fc-month-view .fc-bg .fc-day[data-date][aria-label]", minimum: 1)
      rerendered_cell = page.evaluate_script(<<~JS)
        (() => {
          const selector = ".fc-month-view .fc-bg .fc-day[data-date='#{next_month_date}']";
          const cell = document.querySelector(selector);
          const date = cell.getAttribute("data-date");

          return {
            date,
            label: cell.getAttribute("aria-label"),
            expectedLabel: `${moment(date, "YYYY-MM-DD").format("dddd, MMMM D, YYYY")}, No events`
          };
        })()
      JS
      expect(rerendered_cell["label"]).to eq(rerendered_cell["expectedLabel"])
    end
  end

  def expected_date_label(date, prefix: nil, count: "No events", include_week_context: false)
    date_label = page.evaluate_script(
      "moment('#{date.to_fs(:no_time)}', 'YYYY-MM-DD').format('dddd, MMMM D, YYYY')"
    )
    if date == Time.zone.today
      date_label = "Today, #{date_label}"
    elsif include_week_context && current_week?(date)
      date_label = "This week, #{date_label}"
    end
    [prefix, date_label, count].compact.join(", ")
  end

  def expected_time_slot_label(date, time, include_week_context: false)
    date_label = page.evaluate_script(
      "moment('#{date.to_fs(:no_time)}', 'YYYY-MM-DD').format('dddd, MMMM D, YYYY')"
    )
    if date == Time.zone.today
      date_label = "Today, #{date_label}"
    elsif include_week_context && current_week?(date)
      date_label = "This week, #{date_label}"
    end
    time_label = page.evaluate_script(<<~JS)
      (() => {
        const time = moment(#{time.to_json}, "HH:mm:ss");
        return time.minutes() === 0 ? time.format("h A") : time.format("h mm A");
      })()
    JS
    "#{date_label}, #{time_label}"
  end

  def expected_grid_label(view_selector, view_name)
    page.evaluate_script(<<~JS)
      (() => {
        const viewSelector = #{view_selector.to_json};
        const viewName = #{view_name.to_json};
        const times = Array.from(
          document.querySelectorAll(`${viewSelector} .fc-slats tr[data-time]`)
        ).map((row) => row.getAttribute("data-time"));
        const start = moment(times[0], "HH:mm:ss");
        const end = moment(times[times.length - 1], "HH:mm:ss");
        const slotMinutes = times.length > 1
          ? moment(times[1], "HH:mm:ss").diff(start, "minutes")
          : 30;
        end.add(slotMinutes > 0 ? slotMinutes : 30, "minutes");
        const label = (time) => time.minutes() === 0
          ? time.format("h A")
          : time.format("h mm A");
        const interval = slotMinutes === 30
          ? "half-hour time slots"
          : `${slotMinutes}-minute time slots`;
        return `${viewName}. All Day row followed by ${interval} from ${label(start)} ` +
          `to ${label(end)}. #{event_navigation_instructions}`;
      })()
    JS
  end

  def event_navigation_instructions
    "Use arrow keys to navigate. Tab reviews events in the current view or leaves the calendar " \
      "when there are none. Alt+Down reviews events for the focused date or time. " \
      "Escape returns from an event to its calendar location"
  end

  def month_day_cell_selector(date)
    ".fc-month-view .fc-bg .fc-day[data-date='#{date.to_fs(:no_time)}']"
  end

  def accessible_date(date)
    page.evaluate_script(
      "moment('#{date.to_fs(:no_time)}', 'YYYY-MM-DD').format('dddd, MMMM D, YYYY')"
    )
  end

  def current_week?(date)
    date.beginning_of_week(:sunday) == Time.zone.today.beginning_of_week(:sunday)
  end

  def expect_selected(cal1:, cal2:)
    expect(page).send(cal1 ? :to : :not_to, have_content("Cal1 Event"))
    expect(page).send(cal2 ? :to : :not_to, have_content("Cal2 Event"))
    expect(page).to have_field("Foo Room", checked: cal1)
    expect(page).to have_field("Bar Room", checked: cal2)
  end

  def expect_correct_permalink(cur_calendar_id:)
    path = cur_calendar_id ? "/calendars/#{cur_calendar_id}/events" : "/calendars/events"
    permalink_url = "#{path}?view=month&date=#{time2_ymd}"
    expect(page).to have_css(%(a#permalink[href="#{permalink_url}"]))
  end

  # Waits until the event feed has loaded and each named event has its keyboard stop. Keys pressed
  # sooner race the feed: when it lands, FullCalendar redraws the events and focus on them is lost.
  def wait_for_calendar_events(*names)
    expect(page).to have_css("#calendar[data-events-ready='true']")
    names.each { |name| expect(page).to have_css(".fc-event[data-fc-a11y-primary='true']", text: name) }
  end

  def expect_active_gridcell(selector)
    expect(page).to have_css("#{selector}:focus")
  end

  # Presses Enter or Space on the element with a pause before the event that activates it
  # (keypress for Enter, keyup for Space), as a person's key press has. send_keys sends the
  # events back to back.
  def press_key_slowly(selector, key)
    find(selector).execute_script("this.focus()")
    expect(page).to have_css("#{selector}:focus")
    props, steps = {
      enter: [{key: "Enter", code: "Enter", windowsVirtualKeyCode: 13},
        [{type: "rawKeyDown"}, :pause, {type: "char", text: "\r"}, {type: "keyUp"}]],
      space: [{key: " ", code: "Space", windowsVirtualKeyCode: 32},
        [{type: "keyDown", text: " "}, :pause, {type: "keyUp"}]]
    }.fetch(key)
    steps.each do |step|
      next sleep(0.05) if step == :pause
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", **props, **step)
    end
  end

  def expect_sidebar_calendar_list_landmark
    expect(page).to have_css(
      "section[role='region'][aria-labelledby='sidebar-calendar-list-heading'][tabindex='-1'] " \
        "h3#sidebar-calendar-list-heading",
      text: "Calendars"
    )
    expect(page).to have_css(
      "section[role='region'][aria-labelledby='sidebar-calendar-list-heading'] h4.group",
      text: "Reservations"
    )
  end
end
