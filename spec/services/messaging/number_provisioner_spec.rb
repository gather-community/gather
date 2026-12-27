# frozen_string_literal: true

require "rails_helper"

describe Messaging::NumberProvisioner do
  let(:client) { instance_double(Telnyx::Client) }
  let(:community) { Defaults.community }
  let(:registration) do
    create(:messaging_registration, community: community, status: "number_pending", paid_at: Time.current,
      telnyx_brand_id: "b1", telnyx_campaign_id: "c1", approved_at: Time.current, area_code: "607",
      state: "NY")
  end
  subject(:provisioner) { described_class.new(registration, client: client) }

  def refused(status)
    Telnyx::Client::RequestError.new("refused", status: status, body: "{}")
  end

  def number(phone_number)
    [{"phone_number" => phone_number}]
  end

  context "from the start, when everything goes through at once" do
    it "creates the profile and its replies, buys a local number, links it, and approves" do
      expect(client).to receive(:create_messaging_profile)
        .with(name: "#{community.name} (Gather #{community.id})", whitelisted_destinations: ["US"])
        .and_return("id" => "p1")
      expect(client).to receive(:auto_reply_configs).with("p1").and_return([])
      expect(client).to receive(:create_auto_reply_config)
        .with("p1", hash_including(op: "stop", country_code: "US", keywords: include("STOP", "UNSUBSCRIBE"),
          resp_text: start_with("[")))
      expect(client).to receive(:create_auto_reply_config)
        .with("p1", hash_including(op: "info", keywords: %w[HELP INFO], resp_text: include("STOP")))
      expect(client).to receive(:create_auto_reply_config).with("p1", hash_including(op: "start"))
      expect(client).to receive(:available_numbers)
        .with(country_code: "US", phone_number_type: "local", features: ["sms"], limit: 1,
          national_destination_code: "607")
        .and_return(number("+16075550100"))
      expect(client).to receive(:create_number_order)
        .with(phone_numbers: [{phone_number: "+16075550100"}], messaging_profile_id: "p1",
          customer_reference: "community-#{community.id}")
        .and_return("id" => "o1", "status" => "success")
      expect(client).to receive(:link_number_to_campaign)
        .with(phone_number: "+16075550100", campaign_id: "c1")
      expect(client).to receive(:number_campaign).with("+16075550100")
        .and_return("assignmentStatus" => "ASSIGNED")

      expect { provisioner.advance }
        .to have_enqueued_job(Messaging::RegistrationNoticeJob).with(registration.id, "approved")

      registration.reload
      expect(registration).to be_approved
      expect(registration.telnyx_messaging_profile_id).to eq("p1")
      expect(registration.phone_number).to eq("+16075550100")
      expect(registration.auto_replies_set_at).to be_present
      expect(registration.number_ready_at).to be_present
    end
  end

  describe "the automatic replies" do
    before { registration.update!(telnyx_messaging_profile_id: "p1") }

    it "only creates the ones the profile doesn't have, so an interrupted run can be finished" do
      expect(client).to receive(:auto_reply_configs).and_return([{"op" => "stop"}, {"op" => "info"}])
      expect(client).to receive(:create_auto_reply_config).with("p1", hash_including(op: "start")).once
      allow(client).to receive(:available_numbers).and_return([])
      expect(Gather::ErrorReporter.instance).to receive(:report)
      provisioner.advance
      expect(registration.reload.auto_replies_set_at).to be_present
    end
  end

  describe "choosing the number" do
    before { registration.update!(telnyx_messaging_profile_id: "p1", auto_replies_set_at: Time.current) }

    def search(filter)
      receive(:available_numbers).with(hash_including(filter))
    end

    it "falls back to the community's state, then anywhere in the US" do
      expect(client).to search(national_destination_code: "607").and_return([])
      expect(client).to search(administrative_area: "NY").and_return([])
      expect(client).to receive(:available_numbers)
        .with(country_code: "US", phone_number_type: "local", features: ["sms"], limit: 1)
        .and_return(number("+12055550100"))
      expect(client).to receive(:create_number_order).and_return("id" => "o1", "status" => "pending")
      provisioner.advance
      expect(registration.reload.phone_number).to eq("+12055550100")
      expect(registration).to be_number_pending
    end

    it "reports it and tries again later when no number is free" do
      allow(client).to receive(:available_numbers).and_return([])
      expect(client).not_to receive(:create_number_order)
      expect(Gather::ErrorReporter.instance).to receive(:report)
      provisioner.advance
      expect(registration.reload.telnyx_number_order_id).to be_nil
    end

    it "reports a refused order without failing the registration, and tries again later" do
      allow(client).to receive(:available_numbers).and_return(number("+16075550100"))
      expect(client).to receive(:create_number_order).and_raise(refused(422))
      expect(Gather::ErrorReporter.instance).to receive(:report)
      provisioner.advance
      expect(registration.reload).to be_number_pending
      expect(registration.phone_number).to be_nil
    end

    it "raises on a transient error, for the job to retry" do
      allow(client).to receive(:available_numbers).and_raise(refused(503))
      expect { provisioner.advance }.to raise_error(Telnyx::Client::RequestError)
    end
  end

  describe "waiting on the order" do
    before do
      registration.update!(telnyx_messaging_profile_id: "p1", auto_replies_set_at: Time.current,
        telnyx_number_order_id: "o1", phone_number: "+16075550100")
    end

    it "waits while it's pending" do
      expect(client).to receive(:number_order).with("o1").and_return("status" => "pending")
      expect(client).not_to receive(:link_number_to_campaign)
      provisioner.advance
      expect(registration.reload.number_linked_at).to be_nil
    end

    it "starts over with a fresh search when the order fails" do
      expect(client).to receive(:number_order).and_return("id" => "o1", "status" => "failure")
      expect(Gather::ErrorReporter.instance).to receive(:report)
      provisioner.advance
      registration.reload
      expect(registration.telnyx_number_order_id).to be_nil
      expect(registration.phone_number).to be_nil
    end
  end

  describe "waiting on the campaign link" do
    before do
      registration.update!(telnyx_messaging_profile_id: "p1", auto_replies_set_at: Time.current,
        telnyx_number_order_id: "o1", phone_number: "+16075550100", number_linked_at: Time.current)
    end

    it "waits while it's pending" do
      expect(client).to receive(:number_campaign).and_return("assignmentStatus" => "PENDING_ASSIGNMENT")
      provisioner.advance
      expect(registration.reload).to be_number_pending
    end

    it "reports a failed link and links again next time" do
      expect(client).to receive(:number_campaign)
        .and_return("assignmentStatus" => "FAILED_ASSIGNMENT", "failureReasons" => "Nope")
      expect(Gather::ErrorReporter.instance).to receive(:report)
      provisioner.advance
      expect(registration.reload.number_linked_at).to be_nil
      expect(registration).to be_number_pending
    end
  end
end
