# frozen_string_literal: true

module Utils
  module Generators
    class StatementGenerator < Generator
      attr_accessor :community

      def initialize(community:)
        self.community = community
      end

      # Membership Dues isn't built in, since not every community charges dues, but most do, so every
      # community starts with it.
      def generate_seed_data
        Billing::TransactionType.create!(
          community: community,
          code: I18n.t("starter_content.transaction_types.dues.code"),
          label: I18n.t("starter_content.transaction_types.dues.label"),
          effect: :increase,
          manual: true
        )
      end

      def generate_samples
        make_statements
        pay_bills
      end

      private

      def make_statements
        Billing::StatementJob.perform_now(community.id, no_mail: true)
      end

      def pay_bills
        # All but 4 accounts get paid up.
        Billing::Account.all.shuffle[0..-4].each do |acct|
          next if acct.balance_due <= 0
          Timecop.freeze(rand(20).days) do
            acct.transactions.create!(
              value: acct.balance_due,
              built_in_type_id: "payment",
              incurred_on: Time.zone.today,
              description: I18n.t("sample_data.payment_description", number: rand(10_000)),
              created_at: community.created_at,
              updated_at: community.updated_at
            )
          end
        end
      end
    end
  end
end
