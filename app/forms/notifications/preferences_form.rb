# frozen_string_literal: true

module Notifications
  # Edits a user's notification preferences. Has one boolean field per configurable kind and channel,
  # named like `meal_reminder_email`, so that adding a channel later just adds fields.
  # Also has one checkbox per email list the user is on, in `lists[<list id>]`, checked when subscribed.
  # Unchecking one creates a Groups::Mailman::OptOut and checking it again deletes it.
  class PreferencesForm
    include ActiveModel::Conversion
    include ActiveModel::Validations

    attr_reader :user

    def self.model_name
      ActiveModel::Name.new(self, nil, "Notifications::Preferences")
    end

    def self.field_name(kind, channel)
      :"#{kind.key}_#{channel}"
    end

    def self.field_names
      Catalog.configurable.flat_map do |kind|
        Catalog::CHANNELS.map { |channel| field_name(kind, channel) }
      end
    end

    Catalog.configurable.each do |kind|
      Catalog::CHANNELS.each do |channel|
        define_method(field_name(kind, channel)) { user.notification_enabled?(kind.key, channel: channel) }
      end
    end

    def initialize(user:, policy:)
      @user = user
      @policy = policy
    end

    # Groups whose email list this user is on, by name.
    def groups_with_lists
      @groups_with_lists ||= Groups::Group.active.with_user(user)
        .where(id: Groups::Mailman::List.select(:group_id)).includes(mailman_list: :domain).by_name.to_a
    end

    def subscribed_to?(list)
      !list.opted_out?(user)
    end

    def persisted?
      true
    end

    # Kinds this user can see, configurable and required, grouped by section in section order.
    def kinds_by_section
      kinds = Catalog.listed.select { |k| k.visible_to?(user) }.group_by(&:section)
      Catalog::SECTIONS.filter_map { |section| [section, kinds[section]] if kinds[section] }.to_h
    end

    def update(params)
      params = params.permit(@policy.permitted_notification_pref_attributes)
      kinds_by_section.values.flatten.select(&:configurable?).each do |kind|
        Catalog::CHANNELS.each do |channel|
          field = self.class.field_name(kind, channel).to_s
          next unless params.key?(field)
          user.set_notification_pref(kind.key, params[field] == "1", channel: channel)
        end
      end
      ActiveRecord::Base.transaction do
        user.save!
        update_lists(params[:lists] || {})
      end
    end

    private

    # Only lists whose box changed are touched, and only when the list policy allows the change,
    # so a forged field for a list the user isn't on does nothing.
    def update_lists(list_params)
      groups_with_lists.map(&:mailman_list).each do |list|
        value = list_params[list.id.to_s]
        next if value.nil?
        list_policy = Groups::Mailman::ListPolicy.new(user, list)
        if value == "1" && list_policy.opt_in?
          list.opt_outs.where(user: user).destroy_all
        elsif value == "0" && list_policy.opt_out?
          list.opt_outs.create!(user: user)
        end
      end
    end
  end
end
