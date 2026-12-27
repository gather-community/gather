# frozen_string_literal: true

require "net/http"

module Telnyx
  # Thin HTTP client for the Telnyx API, authenticated by a bearer API key. Covers the calls the setup
  # flow makes: 10DLC registration, then the community's messaging profile and number. See
  # https://developers.telnyx.com.
  #
  # There's no sandbox for 10DLC: every create call here is real and billed (registering a brand costs
  # $4.50, submitting a campaign $15, a number $1 a month). Specs stub HTTP with WebMock.
  #
  # The 10DLC endpoints return the object at the top level. The rest of the Telnyx API wraps it in
  # "data", which the methods for those endpoints unwrap, so every method returns the object (or list)
  # itself.
  class Client
    class RequestError < StandardError
      attr_reader :status, :body

      def initialize(message, status: nil, body: nil)
        super(message)
        @status = status
        @body = body
      end
    end

    def configured?
      api_key.present?
    end

    # https://developers.telnyx.com/api-reference/brands/create-brand
    def create_brand(**attrs)
      request(:post, "10dlc/brand", attrs)
    end

    def brand(brand_id)
      request(:get, "10dlc/brand/#{brand_id}")
    end

    # https://developers.telnyx.com/api-reference/campaign/submit-campaign
    def create_campaign(**attrs)
      request(:post, "10dlc/campaignBuilder", attrs)
    end

    def campaign(campaign_id)
      request(:get, "10dlc/campaign/#{campaign_id}")
    end

    # https://developers.telnyx.com/api-reference/messaging-profiles/create-a-messaging-profile
    def create_messaging_profile(**attrs)
      request(:post, "messaging_profiles", attrs).fetch("data")
    end

    # The automatic replies to keywords (STOP, HELP, ...) set on a messaging profile.
    def auto_reply_configs(profile_id)
      request(:get, "messaging_profiles/#{profile_id}/autoresp_configs").fetch("data")
    end

    # https://developers.telnyx.com/docs/messaging/messages/advanced-opt-in-out
    def create_auto_reply_config(profile_id, **attrs)
      request(:post, "messaging_profiles/#{profile_id}/autoresp_configs", attrs).fetch("data")
    end

    # Numbers that can be ordered now. `filters` become filter[...] query params, e.g.
    # {country_code: "US", national_destination_code: "607", features: ["sms"], limit: 1}.
    # https://developers.telnyx.com/api-reference/phone-number-search/list-available-phone-numbers
    def available_numbers(**filters)
      request(:get, "available_phone_numbers?#{filter_query(filters)}").fetch("data")
    end

    # https://developers.telnyx.com/api-reference/phone-number-orders/create-a-number-order
    def create_number_order(**attrs)
      request(:post, "number_orders", attrs).fetch("data")
    end

    def number_order(order_id)
      request(:get, "number_orders/#{order_id}").fetch("data")
    end

    # Links a number to a 10DLC campaign, so carriers accept texts from it. The link is made in the
    # background; #number_campaign says when it's done (assignmentStatus ASSIGNED).
    def link_number_to_campaign(phone_number:, campaign_id:)
      request(:post, "10dlc/phone_number_campaigns", {phoneNumber: phone_number, campaignId: campaign_id})
    end

    def number_campaign(phone_number)
      request(:get, "10dlc/phone_number_campaigns/#{ERB::Util.url_encode(phone_number)}")
    end

    private

    def request(method, path, body = nil)
      uri = URI.parse("#{Settings.telnyx.base_url}/#{path}")
      request = (method == :post) ? Net::HTTP::Post.new(uri) : Net::HTTP::Get.new(uri)
      request["Authorization"] = "Bearer #{api_key}" # rubocop:disable Gather/HardCodedString
      request["Accept"] = "application/json"
      if body
        request["Content-Type"] = "application/json"
        request.body = body.to_json
      end
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https",
        open_timeout: 10, read_timeout: 30) do |http|
        http.request(request)
      end
      unless response.is_a?(Net::HTTPSuccess)
        raise RequestError.new("Telnyx #{method.upcase} #{path} returned #{response.code}: #{response.body}",
          status: response.code.to_i, body: response.body)
      end
      JSON.parse(response.body)
    rescue SocketError, Timeout::Error, SystemCallError, JSON::ParserError => e
      raise RequestError, "Telnyx #{method.upcase} #{path} failed: #{e.message}"
    end

    def api_key
      Settings.telnyx&.api_key
    end

    # Telnyx's filter[...] query params. An array value repeats the param with [].
    def filter_query(filters)
      pairs = filters.flat_map do |key, value|
        value.is_a?(Array) ? value.map { |v| ["filter[#{key}][]", v] } : [["filter[#{key}]", value]]
      end
      URI.encode_www_form(pairs)
    end
  end
end
