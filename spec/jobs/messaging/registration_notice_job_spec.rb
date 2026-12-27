# frozen_string_literal: true

require "rails_helper"

describe Messaging::RegistrationNoticeJob do
  include_context "jobs"

  let(:community) { Defaults.community }
  let!(:registration) { create(:messaging_registration, community: community, status: "failed") }
  let!(:admin) { create(:user, community: community).tap { |u| u.add_role(:admin, community) } }
  let!(:other_admin) do
    other = create(:community)
    create(:user, community: other).tap { |u| u.add_role(:admin, other) }
  end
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
