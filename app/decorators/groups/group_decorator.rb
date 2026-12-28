# frozen_string_literal: true

module Groups
  class GroupDecorator < ApplicationDecorator
    delegate_all

    def name_with_suffix
      suffixes = []
      suffixes << t("common.inactive") if inactive?
      suffixes << t("common.hidden") if hidden?
      return name if suffixes.empty?
      t("groups.name_with_suffixes", name: name, suffixes: suffixes.join(", "))
    end

    def name_with_inactive
      active? ? name : t("common.with_inactive", name: name)
    end

    def tr_classes
      [active? ? nil : "inactive", hidden? ? "muted" : nil].compact.join(" ")
    end

    def availability_hint
      cmtys = single_community? ? "single_community" : "multi_community"
      I18n.t("groups.availability_hints.#{cmtys}.#{availability}")
    end

    def user_list(which_users)
      users = case which_users
              when :manager then managers
              when :member then members
              end
      return "[#{t("common.none")}]" if users.empty?
      items = h.safe_join(users.map { |u| h.content_tag(:li, u.decorate.link(show_cmty_if_foreign: :abbrv)) })
      h.content_tag(:ul, items, class: "no-bullets user-list-#{which_users.to_s.dasherize}")
    end

    def show_action_link_set
      ActionLinkSet.new(
        ActionLink.new(object, :join, icon: "user-plus", method: :put,
          path: h.join_groups_group_path(object)),
        leave_action_link,
        ActionLink.new(object, :edit, icon: "pencil", path: h.edit_groups_group_path(object))
      )
    end

    def edit_action_link_set
      ActionLinkSet.new(
        ActionLink.new(object, :deactivate, icon: "times-circle", method: :put, confirm: {name: name},
                                            path: h.deactivate_groups_group_path(object)),
        ActionLink.new(object, :destroy, icon: "trash", method: :delete, confirm: {name: name},
                                         path: h.groups_group_path(object))
      )
    end

    private

    # Nobody can leave an 'everybody' group, but people who look for a Leave button there usually want
    # to stop getting its email. So for those groups the button offers to unsubscribe from the list
    # instead, and is shown only when that's possible.
    def leave_action_link
      unless everybody?
        return ActionLink.new(object, :leave, icon: "user-times", method: :put,
          path: h.leave_groups_group_path(object))
      end

      list = mailman_list
      ActionLink.new(object, :leave, icon: "user-times", method: :put,
        permitted: list.present? && h.policy(list).opt_out?,
        path: list.present? ? h.opt_out_groups_mailman_list_path(list) : nil,
        data: {controller: "confirm", action: "confirm#check",
               confirm_title_value: t("groups.leave_everybody.title"),
               confirm_message_value: t("groups.leave_everybody.message"),
               confirm_confirm_label_value: t("groups.leave_everybody.unsubscribe")})
    end
  end
end
