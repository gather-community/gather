# frozen_string_literal: true

require "rails_helper"

# The public texting program page, which is the website on a community's 10DLC registration. Carrier
# reviewers can't sign in, so it has to work without a user.
describe "texting program page" do
  let(:community) { Defaults.community }

  before { use_subdomain(community.slug) }

  context "once the brand has gone to Telnyx" do
    let!(:registration) do
      create(:messaging_registration, community: community, status: "brand_pending",
        email: "texts@sunnyhill.example", community_website: "https://sunnyhill.example")
    end

    it "shows how the program works to anyone, without signing in" do
      visit("/texting")
      expect(page).to have_title("#{community.name} Texts")
      expect(page).to have_content("#{community.name} uses Gather to send text messages")
      expect(page).to have_content("can only be seen by people who sign in")
      expect(page).to have_content("Reply HELP to any text for help, or STOP")
      # The community's contact email is often a person's own, so the public page leaves it off.
      expect(page).not_to have_content("texts@sunnyhill.example")
      expect(page).to have_link("info@gather.coop", href: "mailto:info@gather.coop")
      expect(page).to have_content("About #{community.name}")
      expect(page).to have_content("#{community.name} is an intentional community in the United States.")
      expect(page).to have_content("To learn more about #{community.name}, visit https://sunnyhill.example.")
      # Again under Contact.
      expect(page).to have_content("#{community.name}'s website is https://sunnyhill.example.")
      expect(page).to have_link("https://sunnyhill.example", href: "https://sunnyhill.example", count: 2)
      expect(page).to have_link("Privacy Policy", href: "/about/privacy-policy")
      within(".opt-in-screenshots") do
        expect(page).to have_css("li img", count: 4)
        expect(page).to have_content("a resident chooses to get text messages")
        expect(page).to have_css("img[alt='Gather texts a code to that number, and they enter it to show " \
          "the number is theirs.']")
      end
      expect(page).not_to have_content("Sign in")
    end

    it "asks search engines not to index it" do
      visit("/texting")
      expect(page).to have_css('meta[name="robots"][content="noindex, nofollow"]', visible: false)
      expect(page.response_headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    end
  end

  context "before setup" do
    it "is not found for the public" do
      visit("/texting")
      expect(page).to be_not_found
    end

    it "is not found for the public while the setup payment hasn't gone through" do
      create(:messaging_registration, community: community, status: "draft")
      visit("/texting")
      expect(page).to be_not_found
    end

    it "is not found for the public while the setup payment is waiting to settle" do
      create(:messaging_registration, community: community, status: "awaiting_payment")
      visit("/texting")
      expect(page).to be_not_found
    end

    it "can be previewed by someone the texting flag is on for" do
      create(:feature_flag, name: "messaging", status: true)
      login_as(create(:admin, community: community), scope: :user)
      visit("/texting")
      expect(page).to have_content("How the Texting Program Works")
      expect(page).not_to have_content("To reach #{community.name}") # no contact email until setup
    end
  end

  it "stays public once approved, since carriers can audit a live campaign" do
    create(:messaging_registration, community: community, status: "approved")
    visit("/texting")
    expect(page).to have_content("How the Texting Program Works")
  end

  it "is not found for the public once the registration has failed" do
    create(:messaging_registration, community: community, status: "failed")
    visit("/texting")
    expect(page).to be_not_found
  end

  it "is not found outside the US" do
    community.update!(country_code: "CA")
    create(:messaging_registration, community: community, status: "approved")
    visit("/texting")
    expect(page).to be_not_found
  end
end
