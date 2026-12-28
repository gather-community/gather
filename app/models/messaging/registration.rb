# frozen_string_literal: true

module Messaging
  # A US community's 10DLC registration: the brand (the community's legal entity) and the campaign
  # (what it sends and how members opt in) that US carriers require before a community can text. One per
  # community. Created by the setup flow (Messaging::SetupForm) and moved along by
  # Messaging::RegistrationSubmitter as Telnyx and the carriers respond.
  #
  # Statuses, in order:
  #   draft            - details saved, setup not paid yet (e.g. the card was declined).
  #   awaiting_payment - setup charged, but the payment hasn't settled (e.g. ACH). Nothing goes to
  #                      Telnyx until it does, because Telnyx bills us the moment we submit.
  #   brand_pending    - brand submitted; waiting for Telnyx to verify it.
  #   campaign_pending - campaign submitted; waiting for carrier review (days to weeks).
  #   number_pending   - carriers approved the campaign (approved_at); Gather is buying the community's
  #                      number and linking it to the campaign (Messaging::NumberProvisioner).
  #   approved         - the number is linked (number_ready_at), so the community can send texts.
  #   failed           - Telnyx or the carriers rejected the brand or campaign (see failure_reason).
  #                      A problem getting the number doesn't fail the registration: it's Gather's to fix.
  class Registration < ApplicationRecord
    STATUSES = %w[draft awaiting_payment brand_pending campaign_pending number_pending approved
      failed].freeze

    # Public companies also need a stock symbol and exchange, which we don't ask for; sole proprietors
    # can't send on behalf of a community. Both are left out on purpose.
    ENTITY_TYPES = %w[NON_PROFIT PRIVATE_PROFIT GOVERNMENT].freeze

    # Field lengths match Telnyx's limits for creating a brand.
    NAME_MAX = 100
    # The prefix that starts every text, in square brackets ("[Twelve Oaks] "). Kept short: it's in every
    # text, and texts are billed by length.
    MESSAGE_PREFIX_MAX = 16
    ADDRESS_MAX = 100
    EMAIL_MAX = 100
    PHONE_MAX = 20
    WEBSITE_MAX = 100
    COMMUNITY_WEBSITE_MAX = 100
    AREA_CODE_LENGTH = 3
    POSTAL_CODE_MAX = 10
    EIN_MAX = 20

    acts_as_tenant :cluster

    encrypts :ein

    belongs_to :community, inverse_of: :messaging_registration

    # Records that the setup invoice has been paid, and starts submitting to Telnyx. Called when a card
    # payment succeeds during setup, and from the invoice.paid webhook for payments that settle later
    # (e.g. ACH). A no-op for an invoice that isn't a setup invoice, or one already recorded, so webhook
    # redeliveries are harmless.
    def self.payment_settled(stripe_invoice_id)
      return if stripe_invoice_id.blank?
      registration = ActsAsTenant.without_tenant { find_by(stripe_invoice_id: stripe_invoice_id) }
      return if registration.nil? || registration.paid_at.present?
      ActsAsTenant.with_tenant(registration.cluster) do
        registration.update!(paid_at: Time.current)
      end
      AdvanceRegistrationJob.perform_later(registration.id)
    end

    STATUSES.each do |s|
      define_method(:"#{s}?") { status == s }
    end

    # Whether the community has paid for setup, so it shouldn't be offered again.
    def paid?
      !draft?
    end

    # Statuses in which the public program page (Messaging::ProgramsController) is shown to everyone.
    # It's public from when the brand goes to Telnyx, since carrier reviewers read it from then on, and
    # stays public once approved: carriers can audit a live campaign at any time, and its message flow
    # links the page. It isn't public before the payment settles, or after a rejection, when nobody is
    # reviewing it. Resubmitting from the console moves the status back into this list.
    PROGRAM_PUBLIC_STATUSES = %w[brand_pending campaign_pending number_pending approved].freeze

    def program_public?
      PROGRAM_PUBLIC_STATUSES.include?(status)
    end

    # Whether Telnyx has the brand and the carriers are still to decide, or have decided.
    def submitted?
      submitted_at.present?
    end
  end
end
