# frozen_string_literal: true

module Billing
  # Lets admins and billers manage their community's own transaction types.
  class TransactionTypesController < ApplicationController
    include Destructible

    before_action -> { nav_context(:billing, :transaction_types) }

    decorates_assigned :transaction_type, :transaction_types
    helper_method :sample_transaction_type

    def index
      authorize(sample_transaction_type)
      # Charges first, then credits, each by name.
      @built_in_types = TransactionType::EFFECTS.flat_map do |effect|
        Gather::Collation.sort_by(BuiltInTransactionType.all.select { |t| t.effect == effect }, &:label)
      end
      @transaction_types = policy_scope(TransactionType).in_community(current_community)
        .deactivated_last.by_label
    end

    def new
      @transaction_type = sample_transaction_type
      authorize(@transaction_type)
      @form = TransactionTypeForm.new(transaction_type: @transaction_type)
    end

    def edit
      @transaction_type = TransactionType.find(params[:id])
      authorize(@transaction_type)
      @form = TransactionTypeForm.new(transaction_type: @transaction_type)
    end

    def create
      @transaction_type = sample_transaction_type
      authorize(@transaction_type)
      @form = build_form
      if @form.save
        flash[:success] = t("billing.transaction_types.created")
        redirect_to(billing_transaction_types_path)
      else
        render(:new)
      end
    end

    def update
      @transaction_type = TransactionType.find(params[:id])
      authorize(@transaction_type)
      @form = build_form
      if @form.save
        flash[:success] = t("billing.transaction_types.updated")
        redirect_to(billing_transaction_types_path)
      else
        render(:edit)
      end
    end

    protected

    def klass
      TransactionType
    end

    private

    def build_form
      TransactionTypeForm.new(transaction_type: @transaction_type,
        params: params.require(:billing_transaction_type),
        permitted: policy(@transaction_type).permitted_attributes)
    end

    def sample_transaction_type
      TransactionType.new(community: current_community)
    end
  end
end
