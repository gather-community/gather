# frozen_string_literal: true

require "rails_helper"

describe "transaction types", js: true do
  let(:actor) { create(:biller) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "create, edit, deactivate, reactivate and delete" do
    visit(billing_transaction_types_path)
    expect(page).to have_content("No custom types yet.")
    # Built-in charges come first, then credits, each by name.
    expect(all("table.transaction-types td.name").map(&:text)).to eq(["Late Fee", "Meal", "Other Charge",
      "Payout", "Opening Balance", "Other Credit", "Payment", "Reimbursement"])

    click_link("Create Type")
    expect(page).to have_field("Unit", with: "each")
    fill_in("Name", with: "Guest Room")
    fill_in("Code", with: "Meal")
    choose("Charge (increases what the household owes)")
    fill_in("Unit", with: "night")
    click_button("Save")
    expect_validation_error("is used by a built-in type")

    fill_in("Code", with: "GuestRoom")
    click_button("Save")
    expect_success("Transaction type created successfully.")
    expect(page).to have_content("guestroom")

    click_link("Guest Room")
    fill_in("Name", with: "Spare Room")
    click_button("Save")
    expect_success("Transaction type updated successfully.")

    click_link("Spare Room")
    click_link("Deactivate")
    click_modal_button
    expect_success("Transaction type deactivated successfully.")
    expect(page).to have_content("Spare Room (Inactive)")

    click_link("Spare Room (Inactive)")
    click_link("reactivate it")
    expect_success("Transaction type activated successfully.")

    click_link("Spare Room")
    click_link("Delete")
    click_modal_button
    expect_success("Transaction type deleted successfully.")
    expect(page).to have_content("No custom types yet.")
  end

  scenario "a type in use can only change whether it's manually addable" do
    type = create(:transaction_type, community: actor.community, label: "Guest Room")
    create(:transaction, built_in_type_id: nil, custom_type: type,
      account: create(:account, community: actor.community))

    visit(edit_billing_transaction_type_path(type))
    expect(page).to have_content("This type has been used")
    expect(page).to have_field("Name", disabled: true)
    expect(page).not_to have_link("Delete")
    uncheck("Manually addable")
    click_button("Save")

    expect_success
    expect(type.reload.manual).to be(false)
  end
end
