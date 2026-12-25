# frozen_string_literal: true

module Messaging
  # The community's public texting program page, at /texting on its Gather address. It's the website on
  # the community's 10DLC registration, so carrier reviewers, who can't sign in, can see who sends the
  # texts and how the program works.
  class ProgramsController < ApplicationController
    skip_before_action :authenticate_user!
    # Public page: there may be no user to authorize, and it shows nothing that isn't already public.
    skip_after_action :verify_pundit_authorization

    before_action :ensure_program_page

    def show
      # Public so carrier reviewers can read it, but not for search engines. The meta tag in the page
      # does the same; the header also covers clients that don't parse HTML.
      response.headers["X-Robots-Tag"] = "noindex, nofollow"
      @template = CampaignTemplate.new(current_community)
      @registration = current_community.messaging_registration
    end

    private

    # Public once the community has set up texting, which the setup page tells the admin makes this page
    # public. Before that, only signed-in people the texting flag is on for can see it, so an admin can
    # preview it from the setup page.
    def ensure_program_page
      return render_not_found unless current_community&.messaging_supported?
      return if current_community.messaging_registration&.paid?
      return if current_user && FeatureFlag.lookup("messaging").on?(current_user)
      render_not_found
    end
  end
end
