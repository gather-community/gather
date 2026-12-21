# frozen_string_literal: true

module Stripe
  # Receives Stripe webhooks. Lives on the apex domain and is authenticated by Stripe
  # signature verification rather than by session. This class reopens the stripe gem's
  # Stripe namespace.
  class WebhooksController < ApplicationController
    skip_before_action :authenticate_user!
    skip_before_action :verify_authenticity_token
    skip_after_action :verify_pundit_authorization

    def create
      payload = request.body.read
      event = construct_event(payload)
      return head(:bad_request) if event.nil?

      # Persist the raw payload for debugging before doing any processing. Then emit a greppable line
      # tying this webhook to a community; the full payload lives in the DB by webhook_id.
      WebhookEvent.record!(event, JSON.parse(payload))
      unless api_release_matches?(event)
        return head(:ok) if overlap_copy?(event)
        report_api_release_mismatch(event)
        return head(:unprocessable_entity)
      end
      log_webhook_arrival(event)

      handle_event(event)
      head(:ok)
    end

    protected

    # Stripe posts to a fixed apex URL with no community subdomain.
    def apex_domain_only
      true
    end

    private

    # A webhook payload is shaped by the API version set on the endpoint in the Stripe dashboard, not by
    # the version our requests use (see config/initializers/stripe.rb). When the two drift apart, field
    # lookups such as InvoiceFields.subscription_id come back nil and the event is silently dropped, so
    # we refuse it loudly instead (see report_api_release_mismatch).
    #
    # Only the release name (the part after the date, e.g. "endive") has to match. Stripe makes breaking
    # changes only at a new release; the monthly versions within one only add fields.
    def api_release_matches?(event)
      api_release(event.api_version) == api_release(::Stripe.api_version)
    end

    # While we move to a new API release, two dashboard endpoints are live, one per release, and Stripe
    # sends every event to both (see config/initializers/stripe.rb). Having a second signing secret set
    # is what says we're in that overlap. The copy from the other release is a duplicate of one we process,
    # so we answer 200 and drop it, which stops Stripe retrying it. Refusing it instead would have Stripe
    # redeliver it hours later, and our handlers act on the event type (TopupProcessor credits on any
    # invoice.paid), so a late copy could undo a claw-back made in between.
    def overlap_copy?(event)
      return false if Settings.stripe.overlap_webhook_signing_secret.blank?
      Rails.logger.info("Stripe webhook #{event.id} dropped: #{event.api_version} copy, release overlap")
      true
    end

    # Outside an overlap, a mismatch means an endpoint was left behind. We store the event, report it,
    # and refuse it with a 422, so Stripe retries it for up to three days. Once the endpoint is fixed
    # the retries are processed, unless the endpoint is deleted first, which cancels them.
    def report_api_release_mismatch(event)
      Gather::ErrorReporter.instance.report(
        RuntimeError.new("Stripe webhook API version doesn't match the pinned version"),
        data: {event_id: event.id, event_api_version: event.api_version, pinned: ::Stripe.api_version}
      )
    end

    def api_release(version)
      version.to_s.split(".", 2).second
    end

    def handle_event(event)
      object = event.data.object
      case object.object
      when "invoice"
        reconcile_topup(event, object)
        ::Messaging::Registration.payment_settled(object.id) if event.type == "invoice.paid"
        enqueue_sync(InvoiceFields.subscription_id(object))
      when "subscription"
        reap_ended_topup(object.id) if event.type == "customer.subscription.deleted"
        enqueue_sync(object.id)
      end
    end

    # A topup subscription reaching its scheduled end. The local row must go, because a canceled
    # subscription reads back from Stripe as a healthy active topup — cancel_at_period_end flips to
    # false and the item and price stay readable — so the row would otherwise present a dead topup as
    # live forever. The wallet balance is untouched; see MessagingTopup#reap_if_canceled!. A no-op for
    # the base subscription's id, which enqueue_sync handles instead.
    def reap_ended_topup(stripe_subscription_id)
      return if stripe_subscription_id.blank?
      ActsAsTenant.without_tenant do
        ::Subscription::MessagingTopup.find_by(stripe_id: stripe_subscription_id)&.reap!
      end
    end

    # Drives the wallet from the invoice's payment lifecycle (see TopupProcessor). Non-topup invoices
    # are a no-op inside the processor.
    def reconcile_topup(event, invoice)
      processor = TopupProcessor.new(invoice, event: event)
      case event.type
      when "invoice.finalized" then processor.credit_if_settled_or_in_flight
      when "invoice.paid" then processor.credit
      when "invoice.payment_failed", "invoice.voided", "invoice.marked_uncollectible" then processor.claw_back
      end
    end

    # Emits a SUBSCRIPTION-EVENT-LINE tying this webhook to a community (resolved from the base
    # subscription or the topup subscription id), so it's searchable in BetterStack.
    def log_webhook_arrival(event)
      ::Subscription::EventLog.emit(
        event_name: "webhook_arrived",
        community_id: community_id_for(event),
        webhook_type: event.type,
        webhook_id: event.id
      )
    end

    def community_id_for(event)
      object = event.data.object
      sub_id = case object.object
      when "invoice" then InvoiceFields.subscription_id(object)
      when "subscription" then object.id
      end
      return nil if sub_id.blank?
      ActsAsTenant.without_tenant do
        (::Subscription::Subscription.find_by(stripe_id: sub_id) ||
          ::Subscription::MessagingTopup.find_by(stripe_id: sub_id))&.community_id
      end
    end

    # Enqueues a cache refresh for the subscription a webhook event affects. Maps the Stripe
    # subscription id back to our record (across tenants), mirroring TopupProcessor. A no-op when
    # the id is blank or unknown to us. customer.subscription.updated is the catch-all that fires
    # when ACH clears (incomplete -> active) and when microdeposit verification completes.
    def enqueue_sync(stripe_subscription_id)
      return if stripe_subscription_id.blank?
      subscription = ActsAsTenant.without_tenant do
        ::Subscription::Subscription.find_by(stripe_id: stripe_subscription_id)
      end
      ::Subscription::SyncJob.perform_later(subscription.id) if subscription
    end

    # Tries each configured signing secret, since during a release overlap two endpoints post here,
    # each signing with its own secret.
    def construct_event(payload)
      signature = request.headers["Stripe-Signature"]
      webhook_signing_secrets.each do |secret|
        return ::Stripe::Webhook.construct_event(payload, signature, secret)
      rescue ::Stripe::SignatureVerificationError
        next
      end
      Rails.logger.warn("Stripe webhook rejected: Stripe::SignatureVerificationError")
      nil
    rescue JSON::ParserError
      Rails.logger.warn("Stripe webhook rejected: JSON::ParserError")
      nil
    end

    def webhook_signing_secrets
      [Settings.stripe.webhook_signing_secret, Settings.stripe.overlap_webhook_signing_secret].compact_blank
    end
  end
end
