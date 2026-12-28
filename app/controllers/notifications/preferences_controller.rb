# frozen_string_literal: true

module Notifications
  # Lets users choose which notifications they get.
  class PreferencesController < ApplicationController
    def show
      authorize(current_user, :update_notification_prefs?)
      prepare_form
    end

    def update
      authorize(current_user, :update_notification_prefs?)
      prepare_form
      @form.update(params.require(:notifications_preferences))
      flash[:success] = t("notifications.preferences.updated")
      redirect_to(notification_preferences_path)
    end

    protected

    # The show route is linked without a subdomain from the footer of every list email, since one list
    # can span several communities. See Groups::Mailman::TemplatesController.
    def community_for_route
      return nil unless params[:action] == "show"
      current_user.community
    end

    private

    def prepare_form
      @form = PreferencesForm.new(user: current_user, policy: policy(current_user))
    end
  end
end
