# frozen_string_literal: true

module Calendars
  class CalendarsController < ApplicationController
    include Destructible

    decorates_assigned :calendar
    helper_method :sample_calendar

    before_action -> { nav_context(:calendars, :calendars) }

    def index
      authorize(sample_calendar)
      prep_calendar_table
    end

    def show
      @calendar = Calendar.find(params[:id])
      authorize(@calendar)
      @rates = @calendar.rates.newest_first.includes(:type, :created_by)
    end

    def new
      @calendar = sample_calendar
      authorize(@calendar)
      prep_form_vars
    end

    def edit
      @calendar = Calendar.find(params[:id])
      authorize(@calendar)
      prep_form_vars
    end

    def create
      @calendar = sample_calendar
      @calendar.assign_attributes(calendar_params)
      authorize(@calendar)
      @rate_form = RateForm.new(calendar: @calendar, params: rate_params)
      if save_calendar_and_rate
        flash[:success] = t("calendars.created")
        redirect_to(calendars_path)
      else
        prep_form_vars
        render(:new)
      end
    end

    def update
      @calendar = Calendar.find(params[:id])
      authorize(@calendar)
      @calendar.assign_attributes(calendar_params)
      @rate_form = RateForm.new(calendar: @calendar, params: rate_params)
      if save_calendar_and_rate
        flash[:success] = t("calendars.updated")
        redirect_to(calendars_path)
      else
        prep_form_vars
        render(:edit)
      end
    end

    # Moves calendars or groups up or down.
    def move
      @node = Node.find(params[:id])
      authorize(@node)
      delta = case params[:dir]
              when "up" then -1
              when "down" then 1
              else 0
              end
      @node.update!(rank: @node.rank + delta)
      prep_calendar_table
      render(partial: "table")
    end

    protected

    def klass
      Calendar
    end

    private

    def prep_calendar_table
      @calendar_nodes = policy_scope(Node).with_event_counts.in_community(current_community).arrange
    end

    def sample_node
      @sample_node ||= Node.new(community: current_community)
    end

    def sample_calendar
      @sample_calendar ||= Calendar.new(community: current_community,
                                        color: least_used_colors.first)
    end

    # Both are validated before either is saved, so the form shows all the errors at once.
    def save_calendar_and_rate
      calendar_valid = @calendar.valid?
      rate_valid = @rate_form.valid?
      # So the box at the top of the form counts the charge fields' errors too. They're shown under
      # those fields, which belong to the rate form.
      @rate_form.errors.each { |e| @calendar.errors.import(e, attribute: :"rate_#{e.attribute}") }
      return false unless calendar_valid && rate_valid
      Calendar.transaction do
        @calendar.save!
        @rate_form.save!(created_by: current_user)
      end
      RateChangeNoticeJob.perform_later(@rate_form.saved_rate.id) if @rate_form.saved_rate
      true
    end

    def prep_form_vars
      @rate_form ||= RateForm.new(calendar: @calendar)
      @max_photo_size = Calendar.validators_on(:photo).detect { |v| v.is_a?(FileSizeValidator) }.options[:max]
      @group_options = policy_scope(Group).in_community(current_community).by_rank
      least_used_colors
    end

    def least_used_colors
      @least_used_colors ||= Calendar.least_used_colors(current_community)
    end

    # Pundit built-in helper doesn't work due to namespacing
    def calendar_params
      params.require(:calendars_calendar).permit(policy(@calendar).permitted_attributes)
    end

    # Nil, leaving the rate as it is, if the request has no charge fields (as for a system calendar).
    def rate_params
      rate = params.require(:calendars_calendar)[:rate]
      return nil if rate.nil? || @calendar.system?
      rate.permit(policy(@calendar).permitted_rate_attributes)
    end
  end
end
