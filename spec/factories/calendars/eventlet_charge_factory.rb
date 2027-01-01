# frozen_string_literal: true

FactoryBot.define do
  factory :calendar_eventlet_charge, class: "Calendars::EventletCharge" do
    eventlet
    charge_transaction { association(:transaction) }
  end
end
