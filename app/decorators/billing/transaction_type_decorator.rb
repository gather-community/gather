# frozen_string_literal: true

module Billing
  class TransactionTypeDecorator < ApplicationDecorator
    delegate_all

    def label_with_suffix
      safe_str.tap do |str|
        str << label
        str << " (#{t("common.inactive")})" if inactive?
      end
    end

    def effect_name
      t("billing.transaction_types.effects.#{effect}")
    end

    def tr_classes
      active? ? "" : "inactive"
    end

    def edit_action_link_set
      ActionLinkSet.new(
        ActionLink.new(object, :deactivate, icon: "times-circle", method: :put, confirm: {label: label},
          path: h.deactivate_billing_transaction_type_path(object)),
        ActionLink.new(object, :destroy, icon: "trash", method: :delete, confirm: {label: label},
          path: h.billing_transaction_type_path(object))
      )
    end
  end
end
