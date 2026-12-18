# frozen_string_literal: true

FactoryBot.define do
  factory :announcement do
    association :sender, factory: :super_admin
    subject { "Scheduled maintenance this weekend" }
    body { "Gather will be down for about an hour on Saturday morning while we upgrade the servers." }
    signature { Announcement.signature_for(sender) }
  end
end
