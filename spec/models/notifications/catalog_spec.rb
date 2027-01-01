# frozen_string_literal: true

require "rails_helper"

describe Notifications::Catalog do
  # Every email must be accounted for on the notification preferences page.
  # See the Email section of CLAUDE.md.
  it "lists every mailer action exactly once" do
    Rails.application.eager_load!
    app_dir = Rails.root.join("app").to_s
    mailers = ActionMailer::Base.descendants.select do |klass|
      klass.name && Object.const_source_location(klass.name)&.first&.start_with?(app_dir)
    end
    actions = mailers.flat_map do |mailer|
      # AuthMailer inherits actions from Devise::Mailer that we don't use, so only check its own.
      names = (mailer <= Devise::Mailer) ? mailer.public_instance_methods(false) : mailer.action_methods
      names.map { |name| "#{mailer.name}##{name}" }
    end
    expect(actions).to include("MealMailer#meal_reminder", "AuthMailer#reset_password_instructions")

    missing = actions.reject { |action| described_class::BY_MAILER_ACTION.key?(action) }
    expect(missing).to be_empty, "Add these to Notifications::Catalog: #{missing.join(", ")}"

    listed = described_class.all.flat_map(&:mailer_actions)
    expect(listed).to match_array(listed.uniq)
    stale = listed - actions
    expect(stale).to be_empty, "These catalog entries don't match a mailer action: #{stale.join(", ")}"
  end

  it "gives every listed kind a section" do
    described_class.listed.each do |kind|
      expect(described_class::SECTIONS).to include(kind.section)
    end
  end

  describe "Gather announcements" do
    let(:functionality) { described_class.find(:gather_functionality) }
    let(:legal) { described_class.find(:gather_legal) }

    it "are shown to everyone, in the Gather section" do
      user = create(:user)
      expect(functionality.visible_to?(user)).to be(true)
      expect(legal.visible_to?(user)).to be(true)
      expect([functionality.section, legal.section]).to eq(%i[gather gather])
    end

    it "lets people turn off functionality announcements but not legal ones" do
      expect(functionality).to be_configurable
      expect(legal).to be_required
    end
  end

  describe "role updates" do
    let(:kind) { described_class.find(:role_updates) }

    it "are required, in the Gather section, and shown only to people with a role" do
      expect(kind).to be_required
      expect(kind.section).to eq(:gather)
      expect(kind.visible_to?(create(:user))).to be(false)
      expect(kind.visible_to?(create(:admin))).to be(true)
      expect(kind.visible_to?(create(:biller))).to be(true)
    end
  end

  describe "Drive migration requests" do
    let(:kind) { described_class.find(:gdrive_migration_request) }
    let(:migrating) { create(:community) }

    it "are required and shown only in communities with a Drive migration" do
      create(:gdrive_migration_operation, community: migrating)
      expect(kind).to be_required
      expect(kind.visible_to?(create(:user, community: migrating))).to be(true)
      expect(kind.visible_to?(create(:user))).to be(false)
    end
  end
end
