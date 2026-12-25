# frozen_string_literal: true

module SupportForum
  class Error < StandardError; end

  # Talks to the Discourse support forum (Settings.support_forum). Announcements go to its Announcements
  # category, or in test mode to its admin-only Testing category. The forum signs people in through
  # Gather (DiscourseConnect), so a Gather user's forum account is the one whose external ID is their
  # Gather user ID.
  #
  # The API key must be an admin key with the "All Users" level, because it acts as other users:
  # it creates or updates their account with sync_sso, then posts as them.
  class Client
    TIMEOUT = 15 # seconds
    NETWORK_ERRORS = [SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError, EOFError,
      Timeout::Error].freeze # Net::OpenTimeout and Net::ReadTimeout are Timeout::Errors.

    attr_reader :config, :category_key

    def initialize(test_mode: false)
      @config = Settings.support_forum
      @category_key = test_mode ? :test_category_id : :category_id
    end

    # The category announcements are posted to, for linking. Nil if the forum isn't set up.
    def category_url
      return if config&.base_url.blank? || category_id.blank?
      "#{base_url}/c/#{category_id}"
    end

    # Posts a new topic as the given Gather user, creating their forum account first if they don't
    # have one. Returns the topic's URL. Raises SupportForum::Error if the forum refuses.
    def post_topic(user:, title:, raw:)
      check_config
      username = sync_user(user)
      response = request(Net::HTTP::Post.new(uri("/posts.json")), username: username,
        json: {title: title, raw: raw, category: category_id.to_i})
      "#{base_url}/t/#{response["topic_slug"]}/#{response["topic_id"]}"
    end

    # Creates or updates the user's forum account (without them signing in) and returns its username.
    # Sends the same details as SingleSignOnController#sign_on, so the account is the same one they get
    # if they sign in themselves later.
    def sync_user(user)
      sso = DiscourseSingleSignOn.new(secret: sso_secret)
      sso.email = user.email
      sso.external_id = user.id
      sso.name = user.decorate.full_name
      sso.username = sso.name
      sso.custom_fields[:first_name] = user.first_name
      sso.custom_fields[:last_name] = user.last_name
      sso.suppress_welcome_message = true
      response = request(Net::HTTP::Post.new(uri("/admin/users/sync_sso")), username: "system",
        form: sso.signed_params)
      response["username"].presence || raise(Error, "sync_sso returned no username: #{response}")
    end

    private

    def check_config
      missing = [:base_url, :api_key, category_key].select { |key| config&.public_send(key).blank? }
      raise Error, "Support forum settings missing: #{missing.join(", ")}" if missing.any?
    end

    def category_id
      config&.public_send(category_key)
    end

    def base_url
      config.base_url.chomp("/")
    end

    # Falls back to the secret Gather's own sign-in endpoint uses (see SingleSignOnController).
    def sso_secret
      config.sso_secret.presence || Settings.single_sign_on.secret
    end

    def uri(path)
      URI("#{base_url}#{path}")
    end

    def request(req, username:, json: nil, form: nil)
      req["Api-Key"] = config.api_key
      req["Api-Username"] = username
      req["Accept"] = "application/json"
      if json
        req["Content-Type"] = "application/json"
        req.body = json.to_json
      elsif form
        req.set_form_data(form)
      end
      response = Net::HTTP.start(req.uri.host, req.uri.port, use_ssl: req.uri.scheme == "https",
        open_timeout: TIMEOUT, read_timeout: TIMEOUT) { |http| http.request(req) }
      parse(req, response)
    rescue *NETWORK_ERRORS => e
      raise Error, "#{req.method} #{req.uri.path} failed: #{e.class}: #{e.message}"
    end

    def parse(req, response)
      body = begin
        JSON.parse(response.body.to_s)
      rescue JSON::ParserError
        {}
      end
      return body if response.is_a?(Net::HTTPSuccess)
      details = Array.wrap(body["errors"]).join("; ").presence || response.body.to_s.truncate(500)
      raise Error, "#{req.method} #{req.uri.path} returned #{response.code}: #{details}"
    end
  end
end
