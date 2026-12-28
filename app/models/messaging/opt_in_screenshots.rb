# frozen_string_literal: true

module Messaging
  # The captioned screenshots of the member opt-in steps that the public program page shows, because
  # carrier reviewers can't sign in to see the steps themselves. The images are committed under
  # app/assets/images/messaging/opt_in, one per step. Until all of them exist, campaigns can't be
  # submitted, because the message flow promises the page shows them. Dev and test can turn on
  # placeholders instead (Settings.messaging.opt_in_screenshot_placeholders).
  class OptInScreenshots
    STEPS = %w[find agree verify preferences].freeze
    DIR = "messaging/opt_in"
    PLACEHOLDER = "#{DIR}/placeholder.png"

    Screenshot = Struct.new(:step, :image, keyword_init: true)

    # The screenshots in step order, or an empty list if any image is missing.
    def self.all
      images = STEPS.map { |step| image_for(step) }
      return [] if images.any?(&:nil?)
      STEPS.zip(images).map { |step, image| Screenshot.new(step: step, image: image) }
    end

    def self.ready?
      all.any?
    end

    def self.image_for(step)
      path = "#{DIR}/#{step}.png"
      if Rails.root.join("app/assets/images", path).exist?
        path
      elsif Settings.messaging.opt_in_screenshot_placeholders
        PLACEHOLDER
      end
    end
    private_class_method :image_for
  end
end
