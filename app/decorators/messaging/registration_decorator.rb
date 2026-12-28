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

    PROGRESS_STEPS = %i[payment brand campaign number].freeze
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
    # A done step with no date recorded (verified before brand_verified_at existed) shows nothing, and so
    # does a failed one: its usual wait would read as if it were still going.
    def progress_note(step)
      return if step.state == :failed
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
      when "number_pending", "approved" then :number
      when "failed" then brand_verified? ? :campaign : :brand
      end
    end

    def detail_label(attr)
      case attr
      when :address then h.t("messaging.settings.show.address")
      # The number is bought later and may not be in this area code, so here it reads as a request.
      when :area_code then h.t("messaging.settings.show.requested_area_code")
      when :phone_number then h.t("messaging.settings.show.texting_number")
      else h.t("activemodel.attributes.messaging/registration.#{attr}")
      end
    end

    def progress_time(key)
      case key
      when :payment then paid_at
      when :brand then brand_verified_at
      when :campaign then approved_at
      when :number then number_ready_at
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

    # The details given at setup, as [label, value] for the settings page, labeled as on the setup form.
    # Blank optional ones are left out.
    def detail_rows
      {
        phone_number: formatted_number,
        legal_name: legal_name,
        display_name: display_name,
        community_website: community_website_link,
        entity_type: entity_type_label,
        ein: ein,
        address: address,
        email: email,
        phone: formatted_phone,
        message_prefix: message_prefix,
        area_code: area_code
      }.filter_map do |attr, value|
        next if value.blank?
        [detail_label(attr), value]
      end
    end

    def formatted_phone
      phone&.phony_formatted(format: :national)
    end

    # The number the community texts from, once it's bought.
    def formatted_number
      phone_number&.phony_formatted(format: :national)
    end

    # The brand's mailing address, as the carriers have it (US only).
    def address
      h.safe_join([street, "#{city}, #{state} #{postal_code}"], h.tag.br)
    end

    def community_website_link
      h.link_to(community_website, community_website, rel: "noopener") if community_website.present?
    end

    def entity_type_label
      h.t("simple_form.options.messaging_registration.entity_type.#{entity_type}")
    end
  end
end
