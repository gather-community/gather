# frozen_string_literal: true

require "base64"
require "openssl"

module Telnyx
  # Checks the Ed25519 signature Telnyx puts on each webhook, against the account's public key
  # (Settings.telnyx.public_key, from the Mission Control portal under Keys & Credentials > Public Key).
  # Telnyx signs "#{timestamp}|#{raw body}". This follows the telnyx gem's verifier, including its five
  # minute window, which stops an old webhook being replayed.
  module WebhookSignature
    TOLERANCE = 5.minutes
    # The DER prefix that turns a raw 32-byte Ed25519 key into one OpenSSL can read.
    ED25519_SPKI_PREFIX = ["302a300506032b6570032100"].pack("H*").freeze

    module_function

    def valid?(payload, timestamp:, signature:, public_key: Settings.telnyx&.public_key)
      return false if [timestamp, signature, public_key].any?(&:blank?)
      return false if (Time.current.to_i - Integer(timestamp, 10)).abs > TOLERANCE
      key = OpenSSL::PKey.read(ED25519_SPKI_PREFIX + Base64.strict_decode64(public_key))
      key.verify(nil, Base64.strict_decode64(signature), "#{timestamp}|#{payload}")
    rescue ArgumentError, OpenSSL::PKey::PKeyError
      false
    end
  end
end
