# frozen_string_literal: true

FactoryBot.define do
  factory :calendar_rate, class: "Calendars::Rate" do
    calendar
    type { association(:transaction_type, :with_unit, community: calendar.community) }
    charge_per { :night }
    rate { "15.00" }
    created_by { association(:user) }

    # Charging turned off.
    trait :off do
      type { nil }
      charge_per { nil }
      rate { nil }
    end
  end
end
