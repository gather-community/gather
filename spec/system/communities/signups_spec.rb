# frozen_string_literal: true

require "rails_helper"

describe "community signups", js: true do
  let(:approver) do
    user = create(:user)
    user.add_role(:new_community_approver)
    user
  end

  before do
    use_apex_domain
  end

  describe "public signup flow" do
    before do
      allow_any_instance_of(Communities::SignupsController).to receive(:verify_hcaptcha).and_return(true)
    end

    scenario "submit valid application" do
      visit(new_communities_signup_path)
      expect(page).to have_title("Joining Gather!")

      fill_in("First Name", with: "Alice")
      fill_in("Last Name", with: "Smith")
      fill_in("Email Address", with: "alice@example.com")
      fill_in("Community Name", with: "Sunrise Cohousing")
      fill_in("Community URL", with: "sunrise-coho")
      select("United States", from: "Country")
      select("Eastern Time (US & Canada)", from: "Time Zone")
      fill_in("About Your Community", with: "We are a cohousing community. https://sunrise.example.com")
      fill_in("How did you hear about Gather?", with: "A friend at Riverside Commons")

      emails = email_sent_by do
        click_button("Submit Application")
        expect(page).to have_title("Application Submitted")
      end

      expect(page).to have_content("alice@example.com")
      expect(Communities::Signup.last.community_name).to eq("Sunrise Cohousing")
      expect(Communities::Signup.last.referral_source).to eq("A friend at Riverside Commons")
    end

    scenario "shows validation errors for missing fields" do
      visit(new_communities_signup_path)
      click_button("Submit Application")
      expect(page).to have_css(".form-group.has-error")
      expect(page).to have_css(".error", text: "can't be blank")
    end

    scenario "shows validation error for invalid slug format" do
      visit(new_communities_signup_path)
      fill_in("First Name", with: "Alice")
      fill_in("Last Name", with: "Smith")
      fill_in("Email Address", with: "alice@example.com")
      fill_in("Community Name", with: "Test")
      fill_in("Community URL", with: "INVALID SLUG!")
      select("United States", from: "Country")
      select("Eastern Time (US & Canada)", from: "Time Zone")
      fill_in("About Your Community", with: "Test community https://example.com")
      click_button("Submit Application")
      expect(page).to have_css(".error", text: "only lowercase")
    end

    scenario "shows taken error when slug matches existing community" do
      existing = create(:community, slug: "sunrise-coho")
      visit(new_communities_signup_path)
      fill_in("First Name", with: "Alice")
      fill_in("Last Name", with: "Smith")
      fill_in("Email Address", with: "alice@example.com")
      fill_in("Community Name", with: "Sunrise Cohousing")
      fill_in("Community URL", with: existing.slug)
      select("United States", from: "Country")
      select("Eastern Time (US & Canada)", from: "Time Zone")
      fill_in("About Your Community", with: "We are a cohousing community. https://example.com")
      click_button("Submit Application")
      expect(page).to have_css(".error", text: "has already been taken")
    end
  end

  describe "captcha failure" do
    before do
      allow_any_instance_of(Communities::SignupsController).to receive(:verify_hcaptcha).and_return(false)
    end

    scenario "re-renders form when captcha fails" do
      visit(new_communities_signup_path)
      fill_in("First Name", with: "Alice")
      fill_in("Last Name", with: "Smith")
      fill_in("Email Address", with: "alice@example.com")
      fill_in("Community Name", with: "Test")
      fill_in("Community URL", with: "test-slug")
      select("United States", from: "Country")
      select("Eastern Time (US & Canada)", from: "Time Zone")
      fill_in("About Your Community", with: "Test https://example.com")
      click_button("Submit Application")
      expect(page).to have_title("Joining Gather!")
      expect(page).to have_css(".error", text: "Captcha")
      expect(Communities::Signup.count).to eq(0)
    end
  end

  describe "approver index" do
    let!(:new_signup) { create(:communities_signup) }
    let!(:creating_signup) { create(:communities_signup, :creating) }

    before do
      login_as(approver, scope: :user)
      use_user_subdomain(approver)
    end

    scenario "shows new applications by default" do
      visit(admin_signups_path)
      expect(page).to have_title("Community Signup Applications")
      expect(page).to have_content(new_signup.community_name)
      expect(page).not_to have_content(creating_signup.community_name)
    end

    scenario "status lens filters applications" do
      visit(admin_signups_path)
      select_lens(:status, "Creating")
      expect(page).not_to have_content(new_signup.community_name)
      expect(page).to have_content(creating_signup.community_name)

      select_lens(:status, "All")
      expect(page).to have_content(new_signup.community_name)
      expect(page).to have_content(creating_signup.community_name)
    end
  end

  describe "review and approve" do
    let!(:signup) { create(:communities_signup) }

    before do
      login_as(approver, scope: :user)
      use_user_subdomain(approver)
    end

    scenario "approve application", perform_jobs: true do
      visit(review_admin_signup_path(signup))
      expect(page).to have_content(signup.community_name)
      expect(page).to have_content(signup.contact_name)

      email_sent_by do
        select("Approve", from: "Action")
        fill_in("Approval Message", with: "Welcome! We're thrilled to have you join Gather.")
        click_button("Submit")
        expect(page).to have_alert(/approved/)
      end

      signup.reload
      expect(signup).to be_created
      expect(signup.reviewed_by).to eq(approver)
      expect(signup.message).to eq("Welcome! We're thrilled to have you join Gather.")

      new_cluster = ActsAsTenant.without_tenant { Cluster.find_by(name: signup.community_name) }
      expect(new_cluster).to be_present
      ActsAsTenant.with_tenant(new_cluster) do
        community = Community.find_by(name: signup.community_name)
        expect(community).to be_present
        expect(community.slug).to eq(signup.slug)
      end
    end

    scenario "shows how the applicant heard about Gather" do
      signup.update!(referral_source: "A friend at Riverside Commons")
      visit(review_admin_signup_path(signup))
      expect(page).to have_content("How They Heard About Us")
      expect(page).to have_content("A friend at Riverside Commons")
    end

    scenario "deny application" do
      visit(review_admin_signup_path(signup))

      emails = email_sent_by do
        select("Deny", from: "Action")
        fill_in("Denial Reason (not sent to user)", with: "Does not meet criteria")
        click_button("Submit")
        expect(page).to have_alert(/denied/)
      end

      signup.reload
      expect(signup).to be_denied
      expect(signup.message).to eq("Does not meet criteria")
      expect(emails.map(&:subject)).to include(match(/Regarding your Gather community application/))
    end
  end

  describe "retry failed setup" do
    let!(:signup) { create(:communities_signup, :failed) }

    before do
      login_as(approver, scope: :user)
      use_user_subdomain(approver)
    end

    scenario "shows the error and sets up the community on retry", perform_jobs: true do
      visit(review_admin_signup_path(signup))
      expect(page).to have_content("Failed")
      expect(page).to have_content("Setup Error")
      expect(page).to have_content("Validation failed: Users is invalid")
      # The message was written at approval, so it's still what the applicant will get.
      expect(page).to have_content("Approval Message")
      expect(page).not_to have_content("Internal Notes")

      emails = email_sent_by do
        click_on("Retry Setup")
        expect_modal(text: signup.contact_email)
        click_modal_button("Retry Setup")
        expect(page).to have_alert(/Retrying community setup/)
      end

      signup.reload
      expect(signup).to be_created
      expect(signup.reviewed_by).to eq(approver)
      expect(signup.failure_message).to be_nil
      expect(emails.map(&:subject)).to include(match(/Community setup complete/))

      visit(review_admin_signup_path(signup))
      expect(page).not_to have_content("Retry Setup")
      expect(page).not_to have_content("Setup Error")
    end

    scenario "no retry button for an application that hasn't failed" do
      signup.update!(status: "created")
      visit(review_admin_signup_path(signup))
      expect(page).not_to have_content("Retry Setup")
    end
  end

  describe "access control" do
    let(:plain_admin) { create(:admin) }

    before do
      login_as(plain_admin, scope: :user)
      use_user_subdomain(plain_admin)
    end

    # Pundit raises NotAuthorizedError which propagates through Puma since
    # show_exceptions=false in test mode. Use raise_server_errors: false so the
    # stored server error doesn't interfere, and verify the page is not accessible.
    scenario "plain admin cannot access signups index", raise_server_errors: false do
      visit(admin_signups_path)
      expect(page).not_to have_title("Community Signup Applications")
    end
  end

  describe "role visibility" do
    context "as super_admin" do
      let(:super_admin) { create(:super_admin) }
      let(:target_user) { create(:user) }

      before do
        login_as(super_admin, scope: :user)
        use_user_subdomain(super_admin)
      end

      scenario "can see new_community_approver checkbox" do
        visit(edit_user_path(target_user))
        expect(page).to have_content("New Community Approver")
      end
    end

    context "as plain admin" do
      let(:admin) { create(:admin) }
      let(:target_user) { create(:user) }

      before do
        login_as(admin, scope: :user)
        use_user_subdomain(admin)
      end

      scenario "cannot see new_community_approver checkbox" do
        visit(edit_user_path(target_user))
        expect(page).not_to have_content("New Community Approver")
      end
    end
  end
end
