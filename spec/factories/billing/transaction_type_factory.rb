# frozen_string_literal: true

FactoryBot.define do
  factory :transaction_type, class: "Billing::TransactionType" do
    community { Defaults.community }
    sequence(:code) { |n| "custom-#{n}" }
    sequence(:label) { |n| "Custom Type #{n}" }
    effect { :increase }
    manual { true }

    trait :credit do
      effect { :decrease }
    end

    trait :with_unit do
      unit { "night" }
    end

    trait :inactive do
      deactivated_at { Time.current }
    end
  end
end
