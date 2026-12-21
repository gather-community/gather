# frozen_string_literal: true

class TransactionsController < ApplicationController
  before_action -> { nav_context(:accounts) }

  decorates_assigned :account, :transaction, :transactions, :last_statement

  def index
    respond_to do |format|
      format.html { index_html }
      format.csv { index_csv }
    end
  end

  def new
    @account = Billing::Account.find(params[:account_id])
    authorize(@account, :update?)
    @transaction = Billing::Transaction.new(incurred_on: Time.zone.today, account: @account)
    authorize(@transaction)
    @form = Billing::TransactionForm.new(transaction: @transaction)
  end

  def create
    @account = Billing::Account.find(params[:account_id])
    authorize(@account, :update?)
    @transaction = Billing::Transaction.new(account: @account)
    authorize(@transaction)
    @form = Billing::TransactionForm.new(transaction: @transaction,
      params: params.require(:billing_transaction), permitted: policy(@transaction).permitted_attributes)
    if @form.valid?
      handle_confirmation_flow
    else
      render(:new)
    end
  end

  private

  def index_html
    # params[:account_id] (via nested route) is required for the HTML case but not CSV
    @account = Billing::Account.find(params[:account_id]).decorate
    @last_statement = @account.last_statement
    authorize(@account, :show?)
    authorize(Billing::Transaction)
    @transactions = policy_scope(Billing::Transaction).includes(account: :community)
      .where(account: @account).no_statement.oldest_first
    @community = @account.community
  end

  def index_csv
    dates = params[:dates].split("-")
    filename_chunk = params[:account_id] ? "account-#{params[:account_id]}" : :community
    col_chunk = params[:col] == "incurred" ? "incd" : "recd"
    filename = csv_filename(filename_chunk, "transactions", col_chunk, *dates)
    export = Billing::TransactionCsvExporter.new(csv_transactions(dates), policy: policy(sample_transaction))
    send_data(export.to_csv, filename: filename, type: :csv)
  end

  def csv_transactions(dates)
    transactions = policy_scope(Billing::Transaction).includes(account: :household)
    transactions = if params[:col] == "incurred"
                     transactions.incurred_between(*dates)
                   else
                     transactions.recorded_between(*dates)
                   end
    transactions = if params[:account_id]
                     transactions.where(account_id: params[:account_id])
                   else
                     transactions.in_community(current_community)
                   end
    # Sort by the stored code, built-in or custom.
    transactions.left_joins(:custom_type).order(:incurred_on).alpha_order(households: :name)
      .order(Arel.sql("COALESCE(billing_transaction_types.code, transactions.built_in_type_id)"))
      .alpha_order(:description)
  end

  def handle_confirmation_flow
    if params[:confirmed] == "1"
      @form.save
      flash[:success] = t("transactions.added")
      redirect_to(accounts_path)
    elsif params[:confirmed] == "0"
      flash.now[:notice] = t("transactions.not_added")
      render(:new)
    else
      render(:confirm)
    end
  end

  def sample_transaction
    Billing::Transaction.new
  end
end
