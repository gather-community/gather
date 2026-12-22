# frozen_string_literal: true

# Undoes texting setup on a dev community so it can be set up again, e.g. with another of the fake
# Telnyx's test EINs (lib/dev/telnyx_stub.ru). Cancels the monthly package's Stripe subscription and
# deletes the community's registration, package and texting ledger.
# Usage: bin/rails "dev:reset_texting[test-achok]"
namespace :dev do
  task :reset_texting, [:slug] => :environment do |_t, args|
    raise "dev:reset_texting only runs in development" unless Rails.env.development?
    unless Stripe.api_key.to_s.start_with?("sk_test_")
      raise "dev:reset_texting only runs with a Stripe test key"
    end
    raise %(Please give a community slug, e.g. bin/rails "dev:reset_texting[foo]") if args[:slug].blank?

    community = ActsAsTenant.without_tenant { Community.find_by!(slug: args[:slug]) }
    ActsAsTenant.with_tenant(community.cluster) do
      if (topup = community.messaging_topup)
        begin
          Stripe::Subscription.cancel(topup.stripe_id)
        rescue Stripe::InvalidRequestError => e
          # Already canceled, or from another Stripe account. Either way there's nothing left to cancel.
          puts "Stripe: #{e.message} (continuing)"
        end
        topup.destroy!
      end
      community.messaging_registration&.destroy!
      Messaging::Account.where(community: community).destroy_all
    end
    puts "Reset texting setup for #{args[:slug]}."
  end
end
