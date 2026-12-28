# frozen_string_literal: true

require "rails_helper"

describe Messaging::CampaignTemplate do
  let(:community) { create(:community, name: "Sunny Hill Cohousing", slug: "sunnyhill") }
  let(:port) { Settings.url.port }
  subject(:template) { described_class.new(community) }

  it "fills in the community, its program page and the privacy policy" do
    expect(template.description).to start_with("Sunny Hill Cohousing is a residential cooperative community")
    expect(template.message_flow).not_to include("/notifications") # reviewers can't sign in to see it
    expect(template.message_flow).to include("gatherdev.org:#{port}/about/privacy-policy")
    expect(template.message_flow).not_to include("opt_in") # the screenshots are on the program page
    expect(template.message_flow).to include("sunnyhill.gatherdev.org:#{port}/texting")
    expect(template.program_url).to eq("http://sunnyhill.gatherdev.org:#{port}/texting")
    expect(template.samples.size).to eq(4) # meals, work, a group and billing
    expect(template.samples).to all(start_with("[Sunny Hill Cohousing]"))
    # Carriers look for opt-out wording in every sample, last so it reads as the sign-off.
    expect(template.samples).to all(end_with("Reply STOP to opt out."))
  end

  it "starts every text with the prefix on the registration, or the one being entered" do
    create(:messaging_registration, community: community, message_prefix: "Sunny Hill")
    expect(template.samples.first).to start_with("[Sunny Hill] Reminder:")
    expect(template.samples[2]).to start_with("[Sunny Hill][Garden Group][From: Pat Lee] ")
    expect([template.opt_in_message, template.help_message, template.opt_out_message])
      .to all(start_with("[Sunny Hill] "))
    expect(described_class.new(community.reload, prefix: "SH").help_message).to start_with("[SH] ")
  end

  it "builds the Telnyx campaign body" do
    body = template.to_telnyx(brand_id: "b1")
    expect(body).to include(brandId: "b1", usecase: "LOW_VOLUME",
      optoutKeywords: "STOP,UNSUBSCRIBE,CANCEL,END,QUIT,STOPALL",
      helpKeywords: "HELP,INFO", embeddedLink: true, referenceId: "gather-community-#{community.id}")
    expect(body.keys).to include(:sample1, :sample2, :sample3, :sample4, :messageFlow, :helpMessage, :optoutMessage)
  end

  it "keeps every field within Telnyx's limits even for the longest community name and slug" do
    community.update!(name: "W" * 20, slug: "a" * Community::SLUG_MAX_LENGTH)
    expect(template.help_message.length).to be <= described_class::SAMPLE_MAX
    expect(template.samples.map(&:length).max).to be <= described_class::SAMPLE_MAX
    expect(template.message_flow.length).to be <= described_class::MESSAGE_FLOW_MAX
  end

  it "refuses to submit until the program page has every opt-in screenshot" do
    allow(Settings.messaging).to receive(:opt_in_screenshot_placeholders).and_return(false)
    expect(template.message_flow).to include("/texting")
    expect { template.to_telnyx(brand_id: "B1") }.to raise_error(described_class::InvalidTemplateError)
  end
end
