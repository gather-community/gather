# frozen_string_literal: true

Stripe.api_key = Settings.stripe.api_key

# Pins the API version our requests use, instead of the one the installed gem pins, so that upgrading the
# gem doesn't also change the shape of what Stripe sends back. Moving to a new API version is its own
# change: read Stripe's changelog for it, update the code, bump this, and at the same deploy create a new
# webhook endpoint at the same version in the Stripe dashboard (an endpoint's version can't be changed),
# swap the signing secret, and delete the old endpoint. Stripe::WebhooksController refuses events whose
# version doesn't match this one, so a forgotten endpoint shows up in Sentry.
Stripe.api_version = "2026-10-28.endive"
