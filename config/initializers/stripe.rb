# frozen_string_literal: true

Stripe.api_key = Settings.stripe.api_key

# Terms: an API version is the full dated string ("2026-10-28.endive"). Its API release is the name after
# the date ("endive"), which Stripe calls a major release. Breaking changes come only with a new release;
# the monthly API versions within one only add things. Neither is the stripe gem's own version (e.g. 20.1).
#
# Pins the API version our requests use, instead of the one the installed gem pins, so that upgrading the
# gem doesn't also change the shape of what Stripe sends back.
#
# Webhook payloads are shaped by the version set on the dashboard endpoint, which can't be changed after
# the endpoint is created. Stripe::WebhooksController compares only the release name ("endive"), so:
#
# - A new monthly version in the same release (2026-10-28.endive -> 2026-11-18.endive) only adds fields.
#   Bump the pin and leave the endpoint alone.
# - A new release (endive -> fable) has breaking changes and needs a new endpoint. To lose no events,
#   run both endpoints for a while. Stripe sends every event to each of them, and the controller
#   processes the copy whose release matches this pin and drops the other with a 200:
#   1. On a branch, update the code for the new shapes and bump the pin. Don't deploy it yet.
#   2. In the dashboard, add an endpoint at the new version, with the same URL plus ?api_release=<name>
#      and the same events, but disabled.
#   3. Set SETTINGS__STRIPE__OVERLAP_WEBHOOK_SIGNING_SECRET to its secret and restart.
#   4. Enable the new endpoint.
#   5. Deploy the branch. The new endpoint's copies are processed from then on.
#   6. Once they're arriving fine, delete the old endpoint. Move the new secret into
#      SETTINGS__STRIPE__WEBHOOK_SIGNING_SECRET, clear the overlap one, and restart.
#   Rolling back the deploy during the overlap is safe: the old copies are processed again.
#
# Outside an overlap, an event from another release means an endpoint was left behind. The controller
# reports it to Sentry and refuses it so Stripe retries it.
Stripe.api_version = "2026-10-28.endive"
