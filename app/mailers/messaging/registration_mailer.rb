# frozen_string_literal: true

module Messaging
  # Tells a community's admins how texting setup turned out: approved with the number ready, or rejected.
  # Sent by Messaging::RegistrationNoticeJob, once per language the admins read email in.
  class RegistrationMailer < ApplicationMailer
    def approved(registration, admins)
      prepare(registration)
      mail(to: admins, subject: t(".subject", community: @community.name))
    end

    def failed(registration, admins)
      prepare(registration)
      mail(to: admins, subject: t(".subject", community: @community.name))
    end

    private

    def prepare(registration)
      @registration = registration.decorate
      @community = registration.community
    end
  end
end
