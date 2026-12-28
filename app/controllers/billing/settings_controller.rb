# frozen_string_literal: true

module Billing
  class SettingsController < ::SettingsController
    include Destructible

    before_action -> { nav_context(:billing, :settings) }

    def destroy_accounts
      authorize(current_community, :destroy_accounts?, policy_class: SettingsPolicy)
      unless deletion_confirmation_matches?(current_community.slug)
        return redirect_to(edit_billing_settings_path, alert: t(".confirmation_mismatch"))
      end

      Billing::Account.where(community_id: current_community.id).destroy_all
      current_community.households.each do |household|
        Billing::AccountManager.instance.account_for(household_id: household.id,
          community_id: current_community.id)
      end

      flash[:success] = t(".success")
      redirect_to(edit_billing_settings_path)
    end

    protected

    def sub_settings
      current_community.settings.billing
    end

    def edit_path
      edit_billing_settings_path
    end
  end
end
