# frozen_string_literal: true

module Billing
  class TransactionTypePolicy < ApplicationPolicy
    alias_method :transaction_type, :record

    class Scope < Scope
      def resolve
        allow_admins_in_community_or(:biller)
      end
    end

    def index?
      active_admin_or?(:biller)
    end

    def show?
      index?
    end

    def new?
      index?
    end

    def edit?
      index?
    end

    def create?
      index?
    end

    def update?
      index?
    end

    def activate?
      index? && transaction_type.inactive?
    end

    def deactivate?
      index? && transaction_type.active?
    end

    def destroy?
      index? && !transaction_type.in_use?
    end

    # Once a type is in use, only `manual` can change (see Billing::TransactionType).
    def permitted_attributes
      transaction_type.in_use? ? %i[manual] : %i[code label effect unit manual]
    end
  end
end
