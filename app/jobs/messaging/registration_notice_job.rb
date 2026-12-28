# frozen_string_literal: true

module Messaging
  # Emails a community's admins that texting setup was approved or rejected (Messaging::RegistrationMailer).
  # Enqueued by RegistrationSubmitter and NumberProvisioner when a registration reaches either end.
  class RegistrationNoticeJob < ApplicationJob
    OUTCOMES = %w[approved failed].freeze

    def perform(registration_id, outcome)
      raise ArgumentError, "Unknown outcome: #{outcome}" unless OUTCOMES.include?(outcome)
      with_object_in_cluster_context(klass: Registration, id: registration_id) do |registration|
        # Admin is a global role, so rolify's with_role(:admin, community) would also find the admins of
        # the cluster's other communities.
        admins = User.with_admin_role.in_community(registration.community_id).active.to_a
        data = {registration_id: registration_id}
        each_recipient_locale_group(admins, kind: :admin_updates, data: data) do |group|
          RegistrationMailer.with(recipient: group).public_send(outcome, registration, group).deliver_now
        end
      end
    end
  end
end
