# frozen_string_literal: true

require "rails_helper"

describe "billing settings", js: true do
  let(:actor) { create(:admin) }
  let!(:household) { create(:household, community: actor.community) }
  let!(:account) do
    account = household.accounts.first || create(:account, household: household, community: actor.community)
    create(:transaction, account: account, incurred_on: Time.zone.today - 2.days)
    create(:transaction, account: account, incurred_on: Time.zone.today - 1.day)
    Billing::Statement.new(account: account, prev_balance: 0).populate!
    account.reload
  end

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "happy path" do
    visit(edit_billing_settings_path)

    fill_in("Billing Contact", with: "billing@example.com")
    click_button("Save")

    expect(page).to have_success_alert("Settings updated successfully.")
    expect(page).to have_field("Billing Contact", with: "billing@example.com")
  end

  scenario "deletes and recreates all accounts after typed confirmation" do
    old_account_id = account.id
    visit(edit_billing_settings_path)

    click_link("Delete All Billing Accounts")
    expect_modal
    fill_in_modal(actor.community.slug)
    click_modal_button

    expect(page).to have_success_alert("All billing accounts were deleted and recreated.")
    expect(Billing::Account.exists?(old_account_id)).to be(false)
    expect(Billing::Account.exists?(household_id: household.id, community_id: actor.community.id))
      .to be(true)
  end

  scenario "refuses when the confirmation text does not match" do
    old_account_id = account.id
    visit(edit_billing_settings_path)

    click_link("Delete All Billing Accounts")
    fill_in_modal("wrong slug")
    click_modal_button

    expect(page).to have_css("div.alert-warning", text: /didn't match/)
    expect(Billing::Account.exists?(old_account_id)).to be(true)
  end
end
