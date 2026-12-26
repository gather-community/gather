# frozen_string_literal: true

class SettingsPolicy < ApplicationPolicy
  # We use the current community as the record since there is no settings class but we do
  # want to deny access to admins from other communities.
  alias community record

  def index?
    active_admin?
  end

  def show?
    active_admin?
  end

  def update?
    active_admin?
  end

  # The community's single sign-on secret lets an outside app sign people in with their Gather account.
  def show_sso_secret?
    active_admin?
  end

  def reset_sso_secret?
    active_admin?
  end

  # Deleting and recreating all billing accounts is destructive, so it is admin-only.
  def destroy_accounts?
    active_admin?
  end
end
