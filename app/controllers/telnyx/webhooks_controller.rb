# frozen_string_literal: true

module Telnyx
  # Receives Telnyx's 10DLC status webhooks for brands, campaigns and numbers. Lives on the apex domain
  # (Telnyx posts to the fixed URL we give it when creating each brand and campaign) and is
  # authenticated by Telnyx's signature, not by session.
  #
  # A webhook only says something changed: it starts the registration's next step, which reads the
  # current status from Telnyx itself. So a redelivered, late or out-of-order webhook does no harm, and
  # AdvanceRegistrationsJob's polling picks up any that never arrive.
  class WebhooksController < ApplicationController
    EVENT_TYPES = %w[10dlc.brand.update 10dlc.campaign.update 10dlc.phone_number.update].freeze

    skip_before_action :authenticate_user!
    skip_before_action :verify_authenticity_token
    skip_after_action :verify_pundit_authorization

    def create
      payload = request.body.read
      unless WebhookSignature.valid?(payload, timestamp: request.headers["telnyx-timestamp"],
        signature: request.headers["telnyx-signature-ed25519"])
        return head(:bad_request)
      end
      event = JSON.parse(payload)["data"] || {}
      advance_registration(event) if EVENT_TYPES.include?(event["event_type"])
      head(:ok)
    rescue JSON::ParserError
      head(:bad_request)
    end

    protected

    def apex_domain_only
      true
    end

    private

    def advance_registration(event)
      details = event["payload"] || {}
      registration = find_registration(brand_id: details["brandId"], campaign_id: details["campaignId"])
      Rails.logger.info("Telnyx webhook", event_type: event["event_type"], event_id: event["id"],
        type: details["type"], status: details["status"], registration_id: registration&.id)
      Messaging::AdvanceRegistrationJob.perform_later(registration.id) if registration
    end

    def find_registration(brand_id:, campaign_id:)
      ActsAsTenant.without_tenant do
        if campaign_id.present?
          Messaging::Registration.find_by(telnyx_campaign_id: campaign_id)
        elsif brand_id.present?
          Messaging::Registration.find_by(telnyx_brand_id: brand_id)
        end
      end
    end
  end
end
