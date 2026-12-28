# frozen_string_literal: true

module Groups
  module Mailman
    class ListsController < ApplicationController
      def sync
        list = List.find(params[:id])
        authorize(list)
        ListSyncJob.perform_later(list_id: list.id)
        flash[:success] = t("groups.list_sync_started")
        redirect_to(groups_group_path(list.group))
      end

      # Opting out and back in do nothing if the user is already out or in. That happens when the
      # button is clicked again on a page from before the change (e.g. after going back).
      def opt_out
        list = List.find(params[:id])
        if list.opted_out?(current_user)
          authorize(list, :show?)
        else
          authorize(list)
          list.opt_outs.create!(user: current_user)
        end
        flash[:success] = t("groups.list_opted_out", address: list.fqdn_listname)
        redirect_to(groups_group_path(list.group))
      end

      def opt_in
        list = List.find(params[:id])
        if list.opted_out?(current_user)
          authorize(list)
          list.opt_outs.where(user: current_user).destroy_all
        else
          authorize(list, :show?)
        end
        flash[:success] = t("groups.list_opted_in", address: list.fqdn_listname)
        redirect_to(groups_group_path(list.group))
      end
    end
  end
end
