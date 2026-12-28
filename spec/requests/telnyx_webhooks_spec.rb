# frozen_string_literal: true

require "rails_helper"

describe "Telnyx webhooks" do
  let(:community) { Defaults.community }
  let!(:registration) do
    create(:messaging_registration, community: community, status: "campaign_pending",
      telnyx_brand_id: "b1", telnyx_campaign_id: "c1")
  end
  let(:key) { OpenSSL::PKey.generate_key("ED25519") }
  # The raw 32-byte public key, base64-encoded, as the Telnyx portal shows it.
  let(:public_key) { Base64.strict_encode64(key.public_to_der[-32..]) }

  before do
    use_apex_domain
    allow(Settings.telnyx).to receive(:public_key).and_return(public_key)
  end

  def event(type, **payload)
    {data: {event_type: type, id: "evt1", payload: payload, record_type: "event"}}.to_json
  end

  def post_signed(body, timestamp: Time.current.to_i, signing_key: key)
    signature = Base64.strict_encode64(signing_key.sign(nil, "#{timestamp}|#{body}"))
    post("/telnyx/webhooks", params: body, headers: {"Content-Type" => "application/json",
                                                     "telnyx-timestamp" => timestamp.to_s,
                                                     "telnyx-signature-ed25519" => signature})
  end

  it "starts the next step of the registration a campaign update is about" do
    expect {
      post_signed(event("10dlc.campaign.update", campaignId: "c1", status: "MNO_PROVISIONED"))
    }.to have_enqueued_job(Messaging::AdvanceRegistrationJob).with(registration.id)
    expect(response).to have_http_status(:ok)
  end

  it "finds the registration by brand for a brand update" do
    expect { post_signed(event("10dlc.brand.update", brandId: "b1", type: "TCR_BRAND_UPDATE")) }
      .to have_enqueued_job(Messaging::AdvanceRegistrationJob).with(registration.id)
  end

  it "accepts and ignores events for registrations it doesn't know, and other event types" do
    expect {
      post_signed(event("10dlc.campaign.update", campaignId: "other"))
      post_signed(event("message.received", id: "m1"))
    }.not_to have_enqueued_job(Messaging::AdvanceRegistrationJob)
    expect(response).to have_http_status(:ok)
  end

  it "refuses a webhook signed with another key" do
    post_signed(event("10dlc.campaign.update", campaignId: "c1"), signing_key: OpenSSL::PKey.generate_key("ED25519"))
    expect(response).to have_http_status(:bad_request)
  end

  it "refuses a webhook signed too long ago, so an old one can't be replayed" do
    post_signed(event("10dlc.campaign.update", campaignId: "c1"), timestamp: 10.minutes.ago.to_i)
    expect(response).to have_http_status(:bad_request)
  end

  it "refuses webhooks while no public key is set" do
    allow(Settings.telnyx).to receive(:public_key).and_return(nil)
    post_signed(event("10dlc.campaign.update", campaignId: "c1"))
    expect(response).to have_http_status(:bad_request)
  end
end
