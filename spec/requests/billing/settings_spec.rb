# frozen_string_literal: true

require "rails_helper"

describe "billing settings" do
  let(:community) { Defaults.community }

  before do
    use_user_subdomain(actor)
    sign_in(actor)
  end

  context "as admin" do
    let(:actor) { create(:admin) }

    it "shows the billing settings page" do
      get(edit_billing_settings_path)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Billing Contact")
      expect(response.body).not_to include("Default Directory Sort")
    end

    it "updates billing settings" do
      patch(billing_settings_path,
        params: {community: {settings: {billing: {contact: "billing@example.com"}}}})
      expect(response).to redirect_to(edit_billing_settings_path)
      expect(community.reload.settings.billing.contact).to eq("billing@example.com")
    end

    it "does not let general settings overwrite billing settings" do
      community.settings.billing.contact = "billing@example.com"
      community.save!
      patch(settings_path, params: {community: {settings: {billing: {contact: "hacked@example.com"}}}})
      expect(community.reload.settings.billing.contact).to eq("billing@example.com")
    end

    describe "deleting all accounts" do
      let!(:household) { create(:household, community: community) }
      let!(:account) do
        account = household.accounts.first || create(:account, household: household, community: community)
        create(:transaction, account: account, incurred_on: Time.zone.today - 2.days)
        create(:transaction, account: account, incurred_on: Time.zone.today - 1.day)
        Billing::Statement.new(account: account, prev_balance: 0).populate!
        account.reload
      end

      it "destroys and recreates accounts after typed confirmation" do
        old_account_id = account.id
        old_statement_ids = account.statements.pluck(:id)
        old_transaction_ids = account.transactions.pluck(:id)

        delete(destroy_accounts_billing_settings_path, params: {confirmation: community.slug})

        expect(response).to redirect_to(edit_billing_settings_path)
        expect(flash[:success]).to be_present
        expect(Billing::Account.exists?(old_account_id)).to be(false)
        expect(Billing::Statement.where(id: old_statement_ids)).to be_empty
        expect(Billing::Transaction.where(id: old_transaction_ids)).to be_empty
        new_account = Billing::Account.find_by(household_id: household.id, community_id: community.id)
        expect(new_account).to be_present
        expect(new_account.id).not_to eq(old_account_id)
        expect(new_account.current_balance).to eq(0)
      end

      it "does nothing when the confirmation does not match" do
        old_account_id = account.id
        delete(destroy_accounts_billing_settings_path, params: {confirmation: "wrong"})
        expect(response).to redirect_to(edit_billing_settings_path)
        expect(flash[:alert]).to be_present
        expect(Billing::Account.exists?(old_account_id)).to be(true)
      end
    end
  end

  context "as biller" do
    let(:actor) { create(:biller) }

    it "forbids viewing billing settings" do
      expect { get(edit_billing_settings_path) }.to raise_error(Pundit::NotAuthorizedError)
    end

    it "forbids deleting accounts" do
      expect { delete(destroy_accounts_billing_settings_path, params: {confirmation: community.slug}) }
        .to raise_error(Pundit::NotAuthorizedError)
    end
  end

  context "as regular user" do
    let(:actor) { create(:user) }

    it "forbids viewing billing settings" do
      expect { get(edit_billing_settings_path) }.to raise_error(Pundit::NotAuthorizedError)
    end
  end
end
