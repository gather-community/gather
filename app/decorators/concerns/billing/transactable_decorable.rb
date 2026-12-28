# frozen_string_literal: true

module Billing
  module TransactableDecorable
    extend ActiveSupport::Concern

    # Options for the type select on the transaction and template forms, grouped into Charges and Credits:
    # the manually addable built-in types and the community's active, manually addable custom types. The
    # record's current type is always included, so editing a template whose type was deactivated keeps it.
    # Each option carries its unit (blank if none) for the billing--transaction-fields controller.
    def transaction_type_select_options(community:, allow_unit: true)
      types = BuiltInTransactionType.all.select(&:manual) +
        TransactionType.in_community(community).active.manual.to_a
      types.reject!(&:unit?) unless allow_unit
      types << type if type && types.none? { |t| t.select_value == type.select_value }
      # The group headings are the labels of the Charge or Credit choice on the transaction type form.
      %i[increase decrease].map do |effect|
        heading = h.t("simple_form.options.billing_transaction_type.effect.#{effect}")
        options = Gather::Collation.sort_by(types.select { |t| t.effect == effect }, &:label).map do |t|
          [t.label, t.select_value, {data: {unit: t.unit.to_s}}]
        end
        [heading, options]
      end
    end
  end
end
