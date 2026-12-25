# frozen_string_literal: true

FactoryBot.define do
  factory :admin_announcement, class: "Admin::Announcement" do
    association :sender, factory: :super_admin
    subject { "Scheduled maintenance this weekend" }
    body { "Gather will be down for about an hour on Saturday morning while we upgrade the servers." }
    signature { Admin::Announcement.signature_for(sender) }
    recipient_roles { Admin::Announcement::DEFAULT_RECIPIENT_ROLES }
  end
end
