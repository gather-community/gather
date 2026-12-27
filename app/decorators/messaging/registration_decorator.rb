# frozen_string_literal: true

module Messaging
  # A community's 10DLC registration, as shown on the texting settings page.
  class RegistrationDecorator < ApplicationDecorator
    delegate_all

    def status_label
      h.t("messaging.registration_statuses.#{display_status}")
    end

    # A sentence explaining the status and what happens next. A failed registration links to support.
    def status_explanation
      if display_status == "failed"
        support = h.link_to(h.t("messaging.registration_explanations.support_link"), Settings.support_url,
          target: "_blank", rel: "noopener")
        h.t("messaging.registration_explanations.failed_html", support: support)
      else
        h.t("messaging.registration_explanations.#{display_status}")
      end
    end

    PROGRESS_STEPS = %i[payment brand campaign approved].freeze
    Step = Struct.new(:key, :state, keyword_init: true)

    # The steps of registration for the progress bar on the settings page, each :done, :current,
    # :failed or :upcoming. A rejection is shown on the step that failed: the campaign once the brand
    # was verified (even if Telnyx refused the campaign outright), otherwise the brand.
    def progress_steps
      current = current_progress_step
      PROGRESS_STEPS.map do |key|
        index = PROGRESS_STEPS.index(key)
        state =
          if approved? || index < PROGRESS_STEPS.index(current) then :done
          elsif index > PROGRESS_STEPS.index(current) then :upcoming
          elsif failed? then :failed
          else :current
          end
        Step.new(key: key, state: state)
      end
    end

    # What's shown under a step: when it finished, once it's done, or else its usual wait. (A card
    # payment settles at once or fails, so payment is only the current step while a bank payment clears.)
    # A done step with no date recorded (verified before brand_verified_at existed) shows nothing.
    def progress_note(step)
      if step.state == :done
        time = progress_time(step.key)
        h.t("messaging.settings.progress.steps.#{step.key}.done_on", date: h.l(time.to_date)) if time
      else
        h.t("messaging.settings.progress.steps.#{step.key}.wait")
      end
    end

    private

    def current_progress_step
      case display_status
      when "draft", "awaiting_payment" then :payment
      when "submitting", "brand_pending" then :brand
      when "campaign_pending" then :campaign
      when "approved" then :approved
      when "failed" then brand_verified? ? :campaign : :brand
      end
    end

    def progress_time(key)
      case key
      when :payment then paid_at
      when :brand then brand_verified_at
      when :campaign, :approved then approved_at
      end
    end

    def brand_verified?
      brand_verified_at.present? || telnyx_campaign_id.present? ||
        RegistrationSubmitter::VERIFIED_IDENTITIES.include?(brand_identity_status)
    end

    # Paid but not yet sent to Telnyx reads as "submitting", not "waiting for payment". It only lasts until
    # the next job run.
    def display_status
      (awaiting_payment? && paid_at.present?) ? "submitting" : status
    end

    public

    def entity_type_label
      h.t("simple_form.options.messaging_registration.entity_type.#{entity_type}")
    end

    def submitted_on
      h.l(submitted_at.to_date) if submitted_at
    end

    def approved_on
      h.l(approved_at.to_date) if approved_at
    end
  end
end
