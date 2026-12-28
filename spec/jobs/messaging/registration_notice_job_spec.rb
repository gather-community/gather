# frozen_string_literal: true

require "rails_helper"

describe Messaging::RegistrationNoticeJob do
  include_context "jobs"

  let(:community) { Defaults.community }
  let!(:registration) { create(:messaging_registration, community: community, status: "failed") }
  # Admin is a global role on the user, which belongs to one community through their household.
  let!(:admin) { create(:user, community: community).tap { |u| u.add_role(:admin) } }
  # Another community in the same cluster.
  let!(:other_admin) { create(:user, community: create(:community)).tap { |u| u.add_role(:admin) } }
  let!(:member) { create(:user, community: community) }
  subject(:job) { described_class.new(registration.id, "failed") }

  it "emails the community's admins" do
    expect { perform_job }.to change { ActionMailer::Base.deliveries.size }.by(1)
    expect(ActionMailer::Base.deliveries.last.to).to eq([admin.email])
  end

  it "refuses an outcome it doesn't know" do
    expect { described_class.new(registration.id, "rejected").perform_now }.to raise_error(ArgumentError)
  end
end
