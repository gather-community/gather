# frozen_string_literal: true

require "rails_helper"

describe "adding a transaction", js: true do
  let(:actor) { create(:biller) }
  let!(:account) { create(:account, :no_activity, community: actor.community) }
  let!(:guest_room) do
    create(:transaction_type, community: actor.community, label: "Guest Room", code: "guestroom",
      unit: "night")
  end

  before do
    create(:transaction_type, community: actor.community, label: "Retired Fee", deactivated_at: Time.current)
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "picking a type from the charges and credits groups" do
    visit(new_account_transaction_path(account))

    within(:select, "Type") do
      within(:xpath, ".//optgroup[@label='Charge (increases what the household owes)']") do
        expect(page).to have_css("option", text: "Payout")
        expect(page).to have_css("option", text: "Guest Room")
        expect(page).not_to have_css("option", text: "Payment")
      end
      within(:xpath, ".//optgroup[@label='Credit (decreases what the household owes)']") do
        expect(page).to have_css("option", text: "Payment")
        expect(page).to have_css("option", text: "Reimbursement")
      end
      expect(page).not_to have_css("option", text: "Retired Fee")
      expect(page).not_to have_css("option", text: "Late Fee")
      expect(page).not_to have_css("option", text: "Meal")
    end
    expect(page).to have_content("Charges increase what the household owes. Credits decrease it.")

    select("Payout", from: "Type")
    expect(page).not_to have_field("Quantity")
    fill_in("Amount", with: "20")
    click_button("Save")

    expect_validation_error("can't be blank")
    expect(page).to have_select("Type", selected: "Payout")

    fill_in("Description", with: "Refund of credit balance")
    click_button("Save")
    expect(page).to have_content("Below is how the new transaction will appear")
    expect(page).to have_content("Payout")
    click_button("Confirm")

    expect_success("Transaction added successfully.")
    expect(Billing::Transaction.last.code).to eq("payout")
    expect(account.reload.total_new_charges).to eq(20)
  end

  scenario "a type priced per unit takes a quantity and unit price" do
    visit(new_account_transaction_path(account))
    select("Guest Room", from: "Type")
    expect(page).not_to have_field("Amount")
    expect(page).to have_css(".quantity-with-unit .unit", text: "night")

    fill_in("Description", with: "Two nights")
    fill_in("Quantity", with: "2")
    expect(page).to have_css(".computed-value", exact_text: "")
    click_button("Save")
    expect_validation_error("can't be blank")

    # The amount appears as soon as both are filled in.
    fill_in("Unit Price", with: "15")
    expect(page).to have_css(".computed-value", text: "$30.00")
    click_button("Save")
    expect(page).to have_content("Below is how the new transaction will appear")
    expect(page).to have_content("Guest Room")
    click_button("Confirm")

    expect_success("Transaction added successfully.")
    expect(Billing::Transaction.last).to have_attributes(custom_type: guest_room, quantity: 2, unit_price: 15,
      value: 30)
  end

  scenario "a decimal quantity and a unit price with up to 4 places" do
    visit(new_account_transaction_path(account))
    select("Guest Room", from: "Type")
    fill_in("Description", with: "Electricity")
    fill_in("Quantity", with: "312.455")
    fill_in("Unit Price", with: "0.13725")
    click_button("Save")
    expect_validation_error("can have at most 2 decimal places")
    expect_validation_error("can have at most 4 decimal places")
    # The fields keep what was typed, not the values rounded to the columns.
    expect(page).to have_field("Quantity", with: "312.455")
    expect(page).to have_field("Unit Price", with: "0.13725")

    fill_in("Quantity", with: "312.45")
    fill_in("Unit Price", with: "0.1372")
    expect(page).to have_css(".computed-value", text: "$42.87")
    click_button("Save")
    expect(page).to have_content("Below is how the new transaction will appear")
    expect(page).to have_content("$0.1372")
    click_button("Confirm")

    expect_success("Transaction added successfully.")
    expect(Billing::Transaction.last).to have_attributes(quantity: BigDecimal("312.45"),
      unit_price: BigDecimal("0.1372"), value: BigDecimal("42.87"))
  end

  scenario "submitting without a type" do
    visit(new_account_transaction_path(account))
    fill_in("Description", with: "Mystery")
    fill_in("Amount", with: "5")
    click_button("Save")

    expect_validation_error("can't be blank")
  end
end
