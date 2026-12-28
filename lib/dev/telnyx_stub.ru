# frozen_string_literal: true

# Fake Telnyx 10DLC API for trying texting setup in dev. Telnyx has no 10DLC sandbox, and every
# brand or campaign submitted to the real API is billed, so dev talks to this instead.
#
# Any EIN not listed below succeeds: the brand is VERIFIED at once, and the campaign is TCR_PENDING
# for DELAY seconds (TELNYX_STUB_DELAY, default 120), then MNO_PROVISIONED (approved). Like Stripe's
# test cards, these EINs fail on purpose:
#
#   00-0000001  brand create refused with a 400 (registration fails at once)
#   00-0000002  brand create returns a 500 every time (the job keeps retrying; registration stays put)
#   00-0000003  brand REGISTRATION_FAILED, with failure reasons
#   00-0000004  brand OK but identity UNVERIFIED (EIN doesn't match the legal name)
#   00-0000005  brand pending for DELAY seconds, then VERIFIED (then a normal campaign)
#   00-0000006  campaign create refused with a 400
#   00-0000007  campaign MNO_REJECTED after DELAY seconds, with failure reasons
#   00-0000008  campaign TCR_FAILED after DELAY seconds
#
# Once a campaign is approved, Gather buys the community a number. The stub has numbers in every area
# code except 555, so requesting 555 shows the fallback to the community's state. Orders succeed and links
# to the campaign are ASSIGNED at once.
#
# State is in memory, so restarting the stub forgets every brand, campaign, profile and number.
# Start it with bin/telnyx-stub, and see "Texting (Telnyx) in Dev" in the README.
require "json"
require "securerandom"

DELAY = Integer(ENV.fetch("TELNYX_STUB_DELAY", "120"))
BRANDS = {}
CAMPAIGNS = {}
PROFILES = {}
ORDERS = {}
LINKS = {}

def json(status, body)
  [status, {"content-type" => "application/json"}, [body.to_json]]
end

def error(status, detail)
  json(status, errors: [{code: status.to_s, title: "Stub error", detail: detail}])
end

def elapsed?(record)
  Time.now.utc - record["created"] >= DELAY
end

def brand_view(brand)
  case brand["ein"]
  when "00-0000003"
    brand.merge("status" => "REGISTRATION_FAILED", "identityStatus" => "UNVERIFIED",
      "failureReasons" => "Stub: brand registration failed (EIN 00-0000003)")
  when "00-0000004"
    brand.merge("status" => "OK", "identityStatus" => "UNVERIFIED",
      "failureReasons" => "Stub: EIN does not match the legal company name (EIN 00-0000004)")
  when "00-0000005"
    elapsed?(brand) ? brand.merge("status" => "OK", "identityStatus" => "VERIFIED")
      : brand.merge("status" => "REGISTRATION_PENDING", "identityStatus" => "SELF_DECLARED")
  else
    brand.merge("status" => "OK", "identityStatus" => "VERIFIED")
  end
end

def campaign_view(campaign)
  ein = BRANDS.dig(campaign["brandId"], "ein")
  return campaign.merge("campaignStatus" => "TCR_PENDING") unless elapsed?(campaign)
  case ein
  when "00-0000007"
    campaign.merge("campaignStatus" => "MNO_REJECTED",
      "failureReasons" => "Stub: carriers rejected the campaign, opt-in unclear (EIN 00-0000007)")
  when "00-0000008"
    campaign.merge("campaignStatus" => "TCR_FAILED",
      "failureReasons" => "Stub: The Campaign Registry failed the campaign (EIN 00-0000008)")
  else
    campaign.merge("campaignStatus" => "MNO_PROVISIONED")
  end
end

def create_brand(attrs)
  case attrs["ein"]
  when "00-0000001" then return error(400, "Stub: brand refused (EIN 00-0000001)")
  when "00-0000002" then return error(500, "Stub: server error (EIN 00-0000002)")
  end
  id = "STUBB#{SecureRandom.hex(3).upcase}"
  BRANDS[id] = attrs.merge("brandId" => id, "created" => Time.now.utc)
  json(200, brand_view(BRANDS[id]))
end

def create_campaign(attrs)
  if BRANDS.dig(attrs["brandId"], "ein") == "00-0000006"
    return error(400, "Stub: campaign refused (EIN 00-0000006)")
  end
  id = "STUBC#{SecureRandom.hex(3).upcase}"
  CAMPAIGNS[id] = attrs.merge("campaignId" => id, "created" => Time.now.utc)
  json(200, campaign_view(CAMPAIGNS[id]))
end

def data(body)
  json(200, data: body)
end

def available_numbers(query)
  area_code = query.dig("filter", "national_destination_code")
  return data([]) if area_code == "555"
  data([{phone_number: "+1#{area_code || "205"}555#{rand(1000..9999)}", features: [{name: "sms"}]}])
end

def create_order(attrs)
  id = "stub-order-#{SecureRandom.hex(3)}"
  ORDERS[id] = {"id" => id, "status" => "success",
                "phone_numbers" => attrs["phone_numbers"].map { |n| n.merge("status" => "success") }}
  data(ORDERS[id])
end

def route(method, path, attrs, query = {})
  case [method, path]
  in ["POST", "/messaging_profiles"]
    id = "stub-profile-#{SecureRandom.hex(3)}"
    PROFILES[id] = attrs.merge("id" => id, "autoresp" => [])
    data(PROFILES[id].except("autoresp"))
  in ["GET", %r{\A/messaging_profiles/(.+)/autoresp_configs\z}]
    data(PROFILES.dig($1, "autoresp") || [])
  in ["POST", %r{\A/messaging_profiles/(.+)/autoresp_configs\z}]
    PROFILES[$1] ? data(attrs.tap { |c| PROFILES[$1]["autoresp"] << c }) : error(404, "profile not found")
  in ["GET", "/available_phone_numbers"] then available_numbers(query)
  in ["POST", "/number_orders"] then create_order(attrs)
  in ["GET", %r{\A/number_orders/(.+)\z}]
    ORDERS[$1] ? data(ORDERS[$1]) : error(404, "order not found")
  in ["POST", "/10dlc/phone_number_campaigns"]
    LINKS[attrs["phoneNumber"]] = attrs.merge("assignmentStatus" => "ASSIGNED")
    json(200, LINKS[attrs["phoneNumber"]])
  in ["GET", %r{\A/10dlc/phone_number_campaigns/(.+)\z}]
    link = LINKS[Rack::Utils.unescape($1)]
    link ? json(200, link) : error(404, "number not linked")
  in ["POST", "/10dlc/brand"] then create_brand(attrs)
  in ["POST", "/10dlc/campaignBuilder"] then create_campaign(attrs)
  in ["GET", %r{\A/10dlc/brand/(.+)\z}]
    BRANDS[$1] ? json(200, brand_view(BRANDS[$1])) : error(404, "brand not found")
  in ["GET", %r{\A/10dlc/campaign/(.+)\z}]
    CAMPAIGNS[$1] ? json(200, campaign_view(CAMPAIGNS[$1])) : error(404, "campaign not found")
  else
    error(404, "stub has no #{method} #{path}")
  end
end

run lambda { |env|
  req = Rack::Request.new(env)
  body = req.body&.read.to_s
  warn "#{Time.now.utc.strftime("%H:%M:%S")} #{req.request_method} #{req.path} #{body[0, 300]}"
  route(req.request_method, req.path, body.empty? ? {} : JSON.parse(body), req.GET)
}
