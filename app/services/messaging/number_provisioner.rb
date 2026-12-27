# frozen_string_literal: true

module Messaging
  # Gets an approved community ready to send: its own Telnyx messaging profile with automatic replies to
  # STOP, HELP and START, a local number on that profile, and the number linked to the community's
  # campaign. One step per call to #advance, called by RegistrationSubmitter while the registration is
  # number_pending. When the link is confirmed, the registration is approved.
  #
  # A profile per community, not one shared one, because Telnyx applies STOP to every number on a
  # profile: on a shared one, a STOP to one community would block texts from all of them.
  #
  # Nothing here fails the registration. The community's part is done once carriers approve the campaign,
  # so a problem at this point is Gather's to fix: requests Telnyx refuses (4xx) are reported to Sentry and
  # the step is tried again at the next poll. Transient errors raise, for the calling job to retry.
  class NumberProvisioner
    # Telnyx's ops for each automatic reply, and the campaign template's message and keywords for it.
    AUTO_REPLIES = {
      "stop" => %w[opt_out_message opt_out_keywords],
      "info" => %w[help_message help_keywords],
      "start" => %w[opt_in_message opt_in_keywords]
    }.freeze

    attr_reader :registration, :client

    def initialize(registration, client:)
      @registration = registration
      @client = client
    end

    def advance
      reported do
        if registration.telnyx_messaging_profile_id.nil? then create_profile
        elsif registration.auto_replies_set_at.nil? then set_auto_replies
        elsif registration.telnyx_number_order_id.nil? then order_number
        elsif registration.number_linked_at.nil? then link_when_ordered
        else check_link
        end
      end
    end

    private

    def community
      registration.community
    end

    def template
      @template ||= CampaignTemplate.new(community)
    end

    def create_profile
      profile = client.create_messaging_profile(name: "#{community.name} (Gather #{community.id})",
        whitelisted_destinations: ["US"])
      registration.update!(telnyx_messaging_profile_id: profile.fetch("id"))
      log("profile_created")
      set_auto_replies
    end

    # Creates the replies the profile doesn't have yet, so a run cut short partway can be finished:
    # Telnyx refuses a second reply for the same keyword.
    def set_auto_replies
      profile_id = registration.telnyx_messaging_profile_id
      existing = client.auto_reply_configs(profile_id).pluck("op")
      (AUTO_REPLIES.keys - existing).each do |op|
        message, keywords = AUTO_REPLIES[op]
        client.create_auto_reply_config(profile_id, op: op, country_code: "US",
          keywords: template.keywords(keywords), resp_text: template.public_send(message))
      end
      registration.update!(auto_replies_set_at: Time.current)
      order_number
    end

    def order_number
      number = find_number
      if number.nil?
        report(RuntimeError.new("No US number with SMS available from Telnyx"))
        return
      end
      order = client.create_number_order(phone_numbers: [{phone_number: number}],
        messaging_profile_id: registration.telnyx_messaging_profile_id,
        customer_reference: "community-#{community.id}")
      registration.update!(telnyx_number_order_id: order.fetch("id"), phone_number: number)
      log("number_ordered", phone_number: number)
      handle_order(order)
    end

    # A local number in the area code the admin asked for, else one in the community's state, else any
    # US number, so approval never stalls on a full area code.
    def find_number
      base = {country_code: "US", phone_number_type: "local", features: ["sms"], limit: 1}
      [
        {national_destination_code: registration.area_code},
        {administrative_area: registration.state},
        {}
      ].each do |filter|
        number = client.available_numbers(**base, **filter).first&.fetch("phone_number")
        return number if number
      end
      nil
    end

    def link_when_ordered
      handle_order(client.number_order(registration.telnyx_number_order_id))
    end

    # Orders with no regulatory requirements (US local numbers have none) usually succeed at once.
    def handle_order(order)
      case order["status"]
      when "success" then link
      when "failure"
        report(RuntimeError.new("Telnyx number order failed"), order_id: order["id"])
        # Start over with a fresh search: the number may have been taken.
        registration.update!(telnyx_number_order_id: nil, phone_number: nil)
      end
    end

    def link
      client.link_number_to_campaign(phone_number: registration.phone_number,
        campaign_id: registration.telnyx_campaign_id)
      registration.update!(number_linked_at: Time.current)
      log("number_linked")
      check_link
    end

    def check_link
      link = client.number_campaign(registration.phone_number)
      case link["assignmentStatus"]
      when "ASSIGNED"
        registration.update!(status: "approved", number_ready_at: Time.current)
        log("number_ready")
        RegistrationNoticeJob.perform_later(registration.id, "approved")
      when "FAILED_ASSIGNMENT"
        report(RuntimeError.new("Telnyx couldn't link the number to the campaign"),
          reasons: link["failureReasons"])
        registration.update!(number_linked_at: nil)
      end
    end

    # Requests Telnyx refuses are reported and retried at the next poll. Anything else re-raises.
    def reported
      yield
    rescue Telnyx::Client::RequestError => e
      raise if e.status.nil? || e.status >= 500 || e.status == 429
      report(e)
    end

    def report(error, **data)
      Gather::ErrorReporter.instance.report(error, data: {registration_id: registration.id, **data})
    end

    def log(event, **data)
      Rails.logger.info("Messaging registration #{event}", registration_id: registration.id,
        community_id: registration.community_id, **data)
    end
  end
end
