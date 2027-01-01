# frozen_string_literal: true

require "rails_helper"

describe Calendars::RateChangeNoticeJob do
  include_context "jobs"

  let(:calendar) { create(:calendar, allow_overlap: true) }
  let(:other_calendar) { create(:calendar, allow_overlap: true) }
  let(:alice) { create(:user) }
  let(:bob) { create(:user) }
  let(:weekly) { IceCube::Rule.weekly.to_hash }
  let!(:alice_series1) { create(:event, calendar: calendar, creator: alice, recurrence_rule: weekly) }
  let!(:alice_series2) { create(:event, calendar: calendar, creator: alice, recurrence_rule: weekly) }
  let!(:bob_series) { create(:event, calendar: calendar, creator: bob, recurrence_rule: weekly) }
  # Not affected: a single booking keeps its rate, a series that has ended, and another calendar's.
  let!(:single) { create(:event, calendar: calendar, creator: bob) }
  let!(:ended) do
    create(:event, calendar: calendar, creator: bob, starts_at: 3.weeks.ago, ends_at: 3.weeks.ago + 1.hour,
      recurrence_rule: IceCube::Rule.weekly.until(2.weeks.ago).to_hash)
  end
  let!(:elsewhere) { create(:event, calendar: other_calendar, creator: bob, recurrence_rule: weekly) }
  let!(:rate) { create(:calendar_rate, calendar: calendar) }

  subject(:job) { described_class.new(rate.id) }

  it "sends each creator one message listing their affected series" do
    calls = record_notifications(Calendars::RateMailer, :rate_change)
    perform_job
    expect(calls).to contain_exactly(
      [alice, rate, contain_exactly(alice_series1, alice_series2)],
      [bob, rate, [bob_series]]
    )
  end

  it "skips series whose creator was deleted" do
    People::UserDeletion.new(user: bob, actor: create(:admin)).perform!
    calls = record_notifications(Calendars::RateMailer, :rate_change)
    perform_job
    expect(calls.map(&:first)).to eq([alice])
  end
end
