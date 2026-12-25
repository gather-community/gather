# frozen_string_literal: true

require "rails_helper"
require "webmock/rspec/matchers" # Only the matchers: webmock/rspec would also change WebMock settings.

describe SupportForum::Client do
  include WebMock::API
  include WebMock::Matchers

  after { WebMock.reset! }

  let(:user) { create(:super_admin, first_name: "Tom", last_name: "Smyth", email: "tom@example.com") }
  let(:config) do
    {base_url: "https://forum.example.com/", api_key: "livekey", category_id: 27, test_category_id: 5,
     sso_secret: nil}
  end
  let(:client) { described_class.new }

  before do
    # A block, so changes the examples make to `config` are seen.
    allow(Settings).to receive(:support_forum) { Config::Options.new(config) }
  end

  describe "#category_url" do
    it "links to the Announcements category, or the Testing category in test mode" do
      expect(client.category_url).to eq("https://forum.example.com/c/27")
      expect(described_class.new(test_mode: true).category_url).to eq("https://forum.example.com/c/5")
    end

    it "is nil if the forum isn't set up" do
      config[:base_url] = nil
      expect(client.category_url).to be_nil
    end
  end

  describe "#post_topic" do
    before do
      stub_request(:post, "https://forum.example.com/admin/users/sync_sso")
        .with(headers: {"Api-Key" => "livekey", "Api-Username" => "system"})
        .to_return(status: 200, body: {id: 9, username: "Tom_Smyth"}.to_json)
    end

    it "syncs the user's account, then posts as them" do
      stub_request(:post, "https://forum.example.com/posts.json")
        .with(headers: {"Api-Key" => "livekey", "Api-Username" => "Tom_Smyth"},
          body: {title: "Upgrade on Saturday", raw: "Hello.", category: 27}.to_json)
        .to_return(status: 200, body: {topic_slug: "upgrade-on-saturday", topic_id: 42}.to_json)

      url = client.post_topic(user: user, title: "Upgrade on Saturday", raw: "Hello.")

      expect(url).to eq("https://forum.example.com/t/upgrade-on-saturday/42")
      expect(a_request(:post, "https://forum.example.com/posts.json")).to have_been_made
      # The sync payload is signed with the live sign-in's secret and carries the Gather user ID.
      expect(a_request(:post, "https://forum.example.com/admin/users/sync_sso").with { |req|
        params = Rack::Utils.parse_query(req.body)
        payload = Rack::Utils.parse_query(Base64.decode64(params["sso"]))
        params["sig"] == OpenSSL::HMAC.hexdigest("sha256", Settings.single_sign_on.secret, params["sso"]) &&
          payload["external_id"] == user.id.to_s && payload["email"] == "tom@example.com" &&
          payload["suppress_welcome_message"] == "true"
      }).to have_been_made
    end

    it "raises with the forum's errors if it refuses the post" do
      stub_request(:post, "https://forum.example.com/posts.json")
        .to_return(status: 422, body: {errors: ["Title is too short"]}.to_json)
      expect { client.post_topic(user: user, title: "Hi", raw: "Hello.") }
        .to raise_error(SupportForum::Error, /422: Title is too short/)
    end

    it "raises if settings are missing" do
      config[:api_key] = nil
      expect { client.post_topic(user: user, title: "Hi", raw: "Hello.") }
        .to raise_error(SupportForum::Error, /missing: api_key/)
    end

    it "posts to the Testing category in test mode" do
      stub_request(:post, "https://forum.example.com/posts.json")
        .with(body: hash_including(category: 5))
        .to_return(status: 200, body: {topic_slug: "x", topic_id: 1}.to_json)

      expect(described_class.new(test_mode: true).post_topic(user: user, title: "T", raw: "R"))
        .to eq("https://forum.example.com/t/x/1")
    end

    it "raises if the Testing category isn't set in test mode" do
      config[:test_category_id] = nil
      expect { described_class.new(test_mode: true).post_topic(user: user, title: "T", raw: "R") }
        .to raise_error(SupportForum::Error, /missing: test_category_id/)
    end

    it "signs with the forum's own secret when one is set" do
      config[:sso_secret] = "forumsecret"
      stub_request(:post, "https://forum.example.com/posts.json")
        .to_return(status: 200, body: {topic_slug: "x", topic_id: 1}.to_json)
      client.post_topic(user: user, title: "T", raw: "R")
      expect(a_request(:post, "https://forum.example.com/admin/users/sync_sso").with { |req|
        params = Rack::Utils.parse_query(req.body)
        params["sig"] == OpenSSL::HMAC.hexdigest("sha256", "forumsecret", params["sso"])
      }).to have_been_made
    end
  end
end
