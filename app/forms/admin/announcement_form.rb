# frozen_string_literal: true

module Admin
  # Form for writing an announcement (see Announcement): who gets it, what kind it is, and its text. Saving it
  # saves a draft, which the operator previews before sending. Test mode is chosen when the draft is first
  # created and can't be changed after.
  class AnnouncementForm
    include ActiveModel::Conversion
    include ActiveModel::Validations
    include ActiveModel::Validations::Callbacks
    extend AttributeNormalizer::ClassMethods

    delegate :subject, :subject=, :body, :kind, :recipient_roles, :test_mode, :test_mode=, :test_mode?,
      :persisted?, :new_record?, :id, :to_param, to: :@announcement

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
    # Test mode sends only to the sender, so the roles don't matter there.
    validates :recipient_roles, presence: true, unless: :test_mode?
    validate :role_updates_not_to_all_users

    # `sender` is only used for a new announcement: whoever writes it sends it.
    def initialize(announcement: nil, sender: nil, params: nil, permitted: [])
      @announcement = announcement ||
        Announcement.new(sender: sender, signature: sender && Announcement.signature_for(sender),
          recipient_roles: Announcement::DEFAULT_RECIPIENT_ROLES)
      return if params.blank?
      params = ActionController::Parameters.new(params) unless params.is_a?(ActionController::Parameters)
      params.permit(permitted).each { |attr, value| send(:"#{attr}=", value) }
    end

    # Checkboxes arrive as strings, with a blank entry that lets an emptied list still be sent. "All users"
    # covers every role, so it replaces any roles chosen with it. Unknown values are dropped.
    def recipient_roles=(values)
      roles = Array.wrap(values).map(&:to_s) & Announcement::RECIPIENT_ROLE_OPTIONS
      roles = [Announcement::ALL_USERS] if roles.include?(Announcement::ALL_USERS)
      @announcement.recipient_roles = roles
    end

    def all_users?
      recipient_roles.include?(Announcement::ALL_USERS)
    end

    # Ignores a value that isn't a kind, which would otherwise raise.
    def kind=(value)
      @announcement.kind = value if Announcement.kinds.key?(value.to_s)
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

    private

    # A role update is for people because of a role they hold, and its email names those roles, so it has
    # to go to chosen roles. The admin_announcements_role_updates_roles constraint backs this up.
    def role_updates_not_to_all_users
      return unless announcement.kind_role_updates? && all_users?
      errors.add(:recipient_roles, :all_users_for_role_updates)
    end
  end
end
