# frozen_string_literal: true

module Admin
  # Form for writing an announcement (see Announcement). Saving it saves a draft, which the operator
  # previews before sending. Test mode is chosen when the draft is first created and can't be changed after.
  class AnnouncementForm
    include ActiveModel::Conversion
    include ActiveModel::Validations
    include ActiveModel::Validations::Callbacks
    extend AttributeNormalizer::ClassMethods

    delegate :subject, :subject=, :body, :test_mode, :test_mode=, :test_mode?, :persisted?,
      :new_record?, :id, :to_param, to: :@announcement

    attr_reader :announcement

    def self.model_name
      Announcement.model_name
    end

    delegate :model_name, to: :class

    normalize_attributes :subject

    validates :subject, presence: true
    validates :subject, length: {minimum: Announcement::SUBJECT_MIN_LENGTH,
                                 maximum: Announcement::SUBJECT_MAX_LENGTH}, allow_blank: true
    validates :body, presence: true
    validates :body, length: {minimum: Announcement::BODY_MIN_LENGTH,
                              maximum: Announcement::BODY_MAX_LENGTH}, allow_blank: true

    # `sender` is only used for a new announcement: whoever writes it sends it.
    def initialize(announcement: nil, sender: nil, params: nil, permitted: [])
      @announcement = announcement ||
        Announcement.new(sender: sender, signature: sender && Announcement.signature_for(sender))
      return if params.blank?
      params = ActionController::Parameters.new(params) unless params.is_a?(ActionController::Parameters)
      params.permit(permitted).each { |attr, value| send(:"#{attr}=", value) }
    end

    # Strips trailing whitespace but keeps leading spaces, which may be indenting the first line.
    def body=(value)
      @announcement.body = value.to_s.rstrip.presence
    end

    def save
      return false unless valid?
      @announcement.save!
      true
    end
  end
end
