# frozen_string_literal: true

require "rails_helper"
require "fileutils"

# Don't delay jobs so that any mails would get sent immediately
describe Utils::Generators::MainGenerator, :without_tenant, :perform_jobs do
  # Classes that are allowed to have no sample data
  NO_SAMPLE_DATA_CLASSES = %w[
    Admin::Announcement
    Billing::Template
    Billing::TemplateMemberType
    Communities::Signup
    Calendars::System::OtherCommunitiesMealsCalendar
    Calendars::EventletCharge
    Domain
    DomainOwnership
    DomainMail::Check
    FeatureFlag
    FeatureFlagUser
    GDrive::Config
    GDrive::Item
    GDrive::ItemGroup
    GDrive::SyncedPermission
    GDrive::Token
    GDrive::Migration::Request
    GDrive::Migration::File
    GDrive::Migration::FolderMap
    GDrive::Migration::Log
    GDrive::Migration::Operation
    GDrive::Migration::Scan
    GDrive::Migration::ScanTask
    Groups::Mailman::List
    Groups::Mailman::OptOut
    Groups::Mailman::User
    MailTestRun
    Meals::Import
    Meals::Message
    Messaging::Account
    Messaging::Registration
    Messaging::Transaction
    People::MemberType
    Subscription::Subscription
    Subscription::Intent
    Subscription::MessagingTopup
    Subscription::ExchangeRate
    Subscription::InflationReading
    Stripe::WebhookEvent
    Wiki::Page
    Wiki::PageVersion
    Work::JobReminderDelivery
    Work::MealJobSyncSetting
  ].freeze

  before do
    FileUtils.rm_rf(Rails.public_path.join("system/test"))
  end

  it "should run and destroy cleanly with sample data and no photos (runs faster)" do
    cluster = nil

    expect do
      main = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: true, photos: false)
      cluster = main.generate
    end.to change { ActionMailer::Base.deliveries.size }.by(0)

    ActsAsTenant.with_tenant(cluster) do
      check_cmty_and_cluster_creation(cluster)
      expect_no_admins

      # Ensure data is getting generated for all classes except those with explicit exceptions.
      Rails.application.eager_load!
      dataless = []
      ApplicationRecord.descendants.each do |model|
        next if model.test_mock? || NO_SAMPLE_DATA_CLASSES.include?(model.name)
        dataless << model.name if model.none?
      end
      expect(dataless).to be_empty, "#{dataless.join(", ")} don't have any sample data"

      # Destroy and check
      Utils::SampleDataRemover.new(cluster).remove
      cluster.communities[0].destroy
      ApplicationRecord.descendants.each do |model|
        next if model.test_mock? || !model.scoped_by_tenant?
        expect(model.count).to eq(0), "Expected to find no #{model.name.pluralize}"
      end
    end
  end

  it "should generate and destroy photos" do
    nil
    main = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: true, photos: true)
    cluster = main.generate

    ActsAsTenant.with_tenant(cluster) do
      # Ensure photos are generated.
      expect(ActiveStorage::Blob.count).to be > 12

      # Destroy and check
      Utils::SampleDataRemover.new(cluster).remove
      cluster.communities[0].destroy
      expect(ActiveStorage::Blob.count).to eq(0)
    end
  end

  it "should run cleanly without sample data" do
    cluster = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: false).generate

    ActsAsTenant.with_tenant(cluster) do
      check_cmty_and_cluster_creation(cluster)
      expect_no_admins

      # Check counts of key classes to ensure sub generators are being called.
      # Detailed counts should be checked in generator specs.
      expect(User.count).to eq(0)
      expect(Groups::Group.count).to eq(1) # Everybody group
      expect(Meals::Meal.count).to eq(0)
      expect(Meals::Formula.count).to eq(1) # Default formula
      expect(Meals::Role.count).to eq(3) # Default roles
      expect(Calendars::Event.count).to eq(0)
      expect(Calendars::Calendar.count).to eq(7)
      expect(Billing::Statement.count).to eq(0)
      expect(ActiveStorage::Blob.count).to eq(0)
    end
  end

  describe "starter content language" do
    it "creates the starter content and sample data in the community's language" do
      cluster = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: true, photos: false,
        locale: "fr").generate

      ActsAsTenant.with_tenant(cluster) do
        community = cluster.communities[0]
        expect(community.settings.locale).to eq("fr")
        expect(Meals::Role.pluck(:title)).to contain_exactly("Chef cuisinier", "Aide-cuisinier", "Nettoyage")
        expect(Meals::Formula.find_by(is_default: true).name).to eq("Formule par défaut")
        expect(Meals::Type.pluck(:name)).to contain_exactly("Adulte", "Ado", "Enfant", "Jeune enfant")
        expect(Meals::Restriction.pluck(:absence)).to include("Sans gluten", "Végan")
        expect(Groups::Group.find_by(availability: "everybody").name).to eq("Toute la communauté")
        expect(Calendars::Node.pluck(:name)).to include("Tous les repas", "Anniversaires", "Réservations")
        expect(community.settings.meals.allergens)
          .to eq("Produits laitiers, Fruits de mer, Soja, Fruits à coque")

        # Sample data too, and sample meals still find their calendars.
        kitchen, dining_room = %i[kitchen dining_room].map do |key|
          I18n.t("sample_data.calendars.#{key}.name", locale: :fr)
        end
        expect(Calendars::Calendar.pluck(:name)).to include(kitchen, dining_room)
        expect(Meals::Meal.first.calendars.map(&:name)).to contain_exactly(kitchen, dining_room)
        sample_titles = I18n.t("sample_data.meals", locale: :fr).values.pluck(:title)
        expect(Meals::Meal.pluck(:title)).to all(be_in(sample_titles))
        expect(Groups::Group.pluck(:name))
          .to include(I18n.t("sample_data.groups.knitting_club.name", locale: :fr))
        expect(Calendars::Event.all.reject(&:meal?).filter_map(&:kind).uniq)
          .to match_array(I18n.t("sample_data.event_kinds", locale: :fr).values)
        expect(User.distinct.pluck(:locale)).to eq(["fr"])
      end
    end

    # Calendar names are unique per community and at most 24 characters, so each locale's must fit.
    Gather::Locales::TRANSLATED.each do |locale|
      it "generates cleanly in #{locale}" do
        cluster = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: false,
          locale: locale).generate

        ActsAsTenant.with_tenant(cluster) do
          expect(Calendars::Node.count).to eq(10)
          expect(Meals::Role.find_by(special: "head_cook").title)
            .to eq(I18n.t("starter_content.meal_roles.head_cook.title", locale: locale))
          expect(Meals::Restriction.pluck(:contains))
            .to include(I18n.t("starter_content.restrictions.vegan.contains", locale: locale))
        end
      end
    end
  end

  # Sample phone numbers used to be North American only, so they failed validation everywhere else.
  it "generates sample data for a community outside North America" do
    cluster = described_class.new(cmty_name: "Foo Community", slug: "foo", country_code: "GB",
      sample_data: true, photos: false).generate

    ActsAsTenant.with_tenant(cluster) do
      expect(User.adults.count).to be > 0
      expect(User.where.not(mobile_phone: nil).pluck(:mobile_phone)).to all(start_with("+44"))
    end
  end

  # perform_deliveries is global to the process, so leaving it off after a failure stopped all mail
  # from the background worker until it was restarted.
  it "turns mail delivery back on when generation fails" do
    allow(Utils::Generators::PeopleGenerator).to receive(:new).and_raise(RuntimeError, "boom")
    main = described_class.new(cmty_name: "Foo Community", slug: "foo", sample_data: true, photos: false)
    expect { main.generate }.to raise_error(RuntimeError, "boom")
    expect(ActionMailer::Base.perform_deliveries).to be(true)
    expect(Cluster.count).to eq(0)
  end

  def check_cmty_and_cluster_creation(cluster)
    expect(Cluster.count).to eq(1)
    expect(cluster.name).to eq("Foo Community")
    expect(Community.find_by(name: "Default")).to be_nil # Default cmty in factories should never be used.
    expect(Community.count).to eq(1)
    expect(cluster.communities[0].name).to eq("Foo Community")
  end

  def expect_no_admins
    # Admins are generated separately.
    expect(User.with_role(:admin).count).to be_zero
    expect(User.with_role(:super_admin).count).to be_zero
  end
end
