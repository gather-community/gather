# frozen_string_literal: true

require "rails_helper"

# The texting setup flow: from the footer, through the setup form and one Stripe charge, to the settings
# page showing the registration under way. Stripe is stubbed at its gem boundary; Telnyx isn't reached,
# because submission happens in a job after the payment settles.
describe "texting setup" do
  let(:actor) { create(:admin) }
  let(:community) { actor.community }
  let!(:subscription) { create(:subscription, community: community, stripe_id: "sub_main1") }
  let(:default_payment_method) { "pm_1" }

  def fake_main_sub
    pi = double("Stripe::PaymentIntent", status: "succeeded", next_action: nil, amount: 1800)
    stripe_subscription_double(
      status: "active", pending_setup_intent: nil, discounts: [],
      default_payment_method: default_payment_method,
      latest_invoice: stripe_invoice_double(payment_intent: pi),
      customer: double(id: "cus_1", email: "admin@example.com",
        invoice_settings: double(default_payment_method: nil))
    )
  end

  def setup_invoice
    product = Messaging::Account::PRODUCT_ID
    stripe_invoice_double(id: "in_setup", currency: "usd", status: "paid", subscription: "sub_topup1",
      payment_intent: double("Stripe::PaymentIntent", status: "succeeded"),
      lines: [
        stripe_invoice_line_double(id: "il_pkg", amount: 1000, currency: "usd", product: product),
        double("Stripe::InvoiceLineItem", id: "il_setup", amount: 2400, currency: "usd",
          pricing: double(price_details: double(product: product, price: "price_x")),
          parent: double(type: "invoice_item_details"))
      ])
  end

  before do
    create(:feature_flag, name: "messaging", status: true)
    allow(Stripe::Subscription).to receive(:retrieve).and_return(fake_main_sub)
    allow(Stripe::Price).to receive(:list).and_return(double(data: []))
    allow(Stripe::Price).to receive(:create).and_return(double(id: "price_1"))
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  def fill_in_organization
    fill_in("Legal Name", with: "Sunny Hill Cohousing Association")
    fill_in("Common Name", with: "Sunny Hill")
    fill_in("Community Website", with: "sunnyhill.org")
    select("Non-profit (tax exempt, 501(c)(3) or equivalent)", from: "Organization Type")
    fill_in("EIN", with: "12-3456789")
    fill_in("Street Address", with: "1 Main St")
    fill_in("City", with: "Ithaca")
    select("NY", from: "State")
    fill_in("ZIP Code", with: "14850")
    fill_in("Contact Email", with: "admin@example.com")
    fill_in("Contact Phone", with: "607-555-1234")
    fill_in("Message Prefix", with: "Sunny Hill")
    fill_in("Area Code", with: "607")
  end

  it "sets up texting with one payment and shows the registration under way" do
    expect(Stripe::Subscription).to receive(:create)
      .with(hash_including(
        add_invoice_items: [hash_including(price_data: hash_including(unit_amount: 2400))]
      ))
      .and_return(double(id: "sub_topup1", latest_invoice: setup_invoice))

    visit(root_path)
    click_link("Texting", match: :first)
    expect(page).to have_content("It isn't set up yet")
    click_link("Set Up Texting")

    expect(page).to have_content("Setup fee (one time)")
    expect(page).to have_content("$24.00")
    expect(page).not_to have_content("$2.00/month")
    expect(page).to have_content("Reply STOP to opt out") # the sample messages, as they'll be submitted
    expect(page).to have_link("#{community.slug}.", href: %r{/texting\z}) # the website, set by Gather
    expect(page).not_to have_field("Website", exact: true) # the brand's website is the texting page
    expect(page).to have_content("you agree to this page being public")
    choose("$10.00/month", match: :prefer_exact)
    fill_in_organization
    check("I understand the $24.00 setup fee isn't refundable")
    click_button("Set Up and Pay")

    expect(page).to have_content("We're registering your community with the carriers")
    expect(page).to have_content("Submitting")
    expect(page).to have_content("$34.00") # the setup fee and first month, credited
    registration = with_default_tenant { community.reload.messaging_registration }
    expect(registration.paid_at).to be_present
    expect(registration.community_website).to eq("https://sunnyhill.org")
    expect(registration.area_code).to eq("607")
    expect(Messaging::AdvanceRegistrationJob).to have_been_enqueued.with(registration.id)
  end

  it "updates the total and the sample texts as the admin chooses", js: true do
    visit(new_messaging_setup_path)
    expect(page).to have_content("Choose a package to see the total.")
    choose("$10.00/month", match: :prefer_exact)
    expect(page).to have_content("$34.00") # the $24.00 setup fee plus the first month
    expect(page).to have_content("$34.00 today ($24.00 for setup plus $10.00 for your first month), " \
      "then $10.00 every month")
    choose("$20.00/month", match: :prefer_exact)
    expect(page).to have_content("$44.00 today ($24.00 for setup plus $20.00 for your first month)")
    expect(page).to have_content("[#{community.name}] You're unsubscribed")

    fill_in("Message Prefix", with: "[Twelve Oaks]:")
    expect(page).to have_content("[Twelve Oaks] You're unsubscribed")
    expect(page).not_to have_content("[#{community.name}]")

    fill_in("Message Prefix", with: "")
    expect(page).to have_content("[#{community.name}] You're unsubscribed")
  end

  it "keeps the details and shows the reason when the card is declined" do
    allow(Stripe::Subscription).to receive(:create)
      .and_raise(Stripe::CardError.new("Your card was declined.", nil))
    visit(new_messaging_setup_path)
    choose("$5.00/month", match: :prefer_exact)
    fill_in_organization
    check("I understand the $24.00 setup fee isn't refundable")
    click_button("Set Up and Pay")

    expect(page).to have_content("Your payment didn't go through: Your card was declined.")
    expect(page).to have_field("Legal Name", with: "Sunny Hill Cohousing Association")
  end

  it "explains what's missing when there's no payment method" do
    allow(Stripe::Subscription).to receive(:retrieve).and_return(fake_main_sub.tap { |s|
      allow(s).to receive(:default_payment_method).and_return(nil)
    })
    visit(messaging_settings_path)
    expect(page).to have_content("needs an active Gather subscription with a payment method")
    expect(page).not_to have_link("Set Up Texting")
  end

  it "links a rejected registration to the support forum" do
    create(:messaging_registration, :paid, community: community, status: "failed")
    visit(messaging_settings_path)
    expect(page).to have_content("The carriers didn't approve your registration. " \
      "Please contact Gather support")
    expect(page).to have_link("Gather support", href: "https://support.forum.gather.coop")
    expect(find_link("Gather support")[:target]).to eq("_blank")
  end

  it "has a Support link in the footer that opens the forum in a new tab" do
    visit(root_path)
    expect(find("#global-footer").find_link("Support", href: "https://support.forum.gather.coop")[:target])
      .to eq("_blank")
  end

  context "in a community outside the US" do
    before { community.update_column(:country_code, "CA") }

    it "shows no texting links, and the settings page says why if visited directly" do
      visit(root_path)
      expect(page).not_to have_link("Texting")
      visit(messaging_settings_path)
      expect(page).to have_content("Texting is only available to communities in the US for now.")
      expect(page).not_to have_link("Set Up Texting")
    end
  end

  context "as a regular member" do
    let(:actor) { create(:user) }

    it "shows no link to texting settings (access is checked in spec/requests/messaging/setups_spec.rb)" do
      visit(root_path)
      expect(page).not_to have_link("Texting")
    end
  end
end
