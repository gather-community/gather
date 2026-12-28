# frozen_string_literal: true

require "rails_helper"

describe "gdrive migration dashboard status" do
  include_context "gdrive"

  let!(:actor) { create(:admin) }
  let!(:config) { create(:gdrive_config) }
  let!(:operation) { create(:gdrive_migration_operation) }

  before do
    use_user_subdomain(actor)
    login_as(actor, scope: :user)
  end

  scenario "before any scan, links to the support forum" do
    visit(gdrive_migration_dashboard_status_path)
    expect(page).to have_content("File scan has not begun. Please contact Gather support.")
    expect(find_link("Gather support", href: "https://support.forum.gather.coop")[:target]).to eq("_blank")
  end
end
