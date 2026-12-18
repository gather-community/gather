# frozen_string_literal: true

module Admin
  # Operator pages for writing announcements to every admin and sending them (see Announcement).
  #
  # Writing one saves a draft and shows a preview of the email. From the preview the operator either
  # makes changes (back to the form) or sends it, which queues AnnouncementJob.
  #
  # `?test=1` on the new page starts a test-mode draft: the email goes only to the sender and the
  # forum post goes to the forum's admin-only Testing category.
  class AnnouncementsController < AdminController
    before_action -> { nav_context(:communities, :announcements) }

    def index
      authorize([:admin, Announcement])
      @announcements = policy_scope([:admin, Announcement]).includes(:sender).newest_first
    end

    def show
      @announcement = find_announcement
      authorize([:admin, @announcement])
    end

    def new
      authorize([:admin, Announcement])
      @form = AnnouncementForm.new(sender: current_user)
      @form.test_mode = params[:test].present?
      prepare_form
    end

    def edit
      @announcement = find_announcement
      authorize([:admin, @announcement])
      @form = AnnouncementForm.new(announcement: @announcement)
      prepare_form
    end

    def create
      authorize([:admin, Announcement])
      @form = AnnouncementForm.new(sender: current_user, params: params.require(:announcement),
        permitted: policy([:admin, Announcement]).permitted_attributes)
      save_and_preview(:new)
    end

    def update
      @announcement = find_announcement
      authorize([:admin, @announcement])
      @form = AnnouncementForm.new(announcement: @announcement, params: params.require(:announcement),
        permitted: policy([:admin, @announcement]).permitted_attributes)
      save_and_preview(:edit)
    end

    def preview
      @announcement = find_announcement
      authorize([:admin, @announcement])
      @recipient_count = @announcement.recipients.size
      test_mode_warning(@announcement)
    end

    def deliver
      @announcement = find_announcement
      authorize([:admin, @announcement])
      @announcement.pending!
      AnnouncementJob.perform_later(@announcement.id)
      flash[:success] = t("admin.announcements.queued")
      redirect_to(admin_announcement_path(@announcement))
    end

    private

    def find_announcement
      policy_scope([:admin, Announcement]).find(params[:id])
    end

    def save_and_preview(failure_template)
      if @form.save
        redirect_to(preview_admin_announcement_path(@form.announcement))
      else
        prepare_form
        render(failure_template, status: :unprocessable_entity)
      end
    end

    def prepare_form
      @recipient_count = @form.announcement.recipients.size
      test_mode_warning(@form.announcement)
    end

    def test_mode_warning(announcement)
      return unless announcement.test_mode?
      flash.now[:alert] = t("admin.announcements.test_mode_warning_html",
        link: forum_link(t("admin.announcements.test_category"), test_mode: true))
    end

    def forum_link(label, test_mode:)
      url = SupportForum::Client.new(test_mode: test_mode).category_url
      url ? view_context.link_to(label, url, target: "_blank", rel: "noopener") : label
    end
    helper_method :forum_link
  end
end
