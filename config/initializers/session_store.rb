# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Several dev envs often run on one machine, each on its own port of gatherdev.org. Browsers match
# cookies by domain, not port, and each env encrypts its cookies with its own secret_key_base. With one
# shared cookie name, using one env replaced the cookie with one the others couldn't read, signing the
# user out there and failing CSRF checks on forms already open. So in development each port gets its
# own cookie.
session_key = Rails.env.development? ? "_gather_session_#{Settings.url.port}" : "_gather_session"

Rails.application.config.session_store(:cookie_store, key: session_key, domain: Settings.url.host)
