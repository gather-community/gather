# frozen_string_literal: true

require "rails_helper"

describe Communities::SignupDecorator do
  describe "#status_label" do
    it "gives each status its own color" do
      expected = {new: "warning", creating: "info", created: "success", denied: "default", failed: "danger"}
      expect(Communities::Signup.statuses.keys.map(&:to_sym)).to match_array(expected.keys)
      expected.each do |status, color|
        html = Communities::Signup.new(status: status).decorate.status_label
        expect(html).to include("label label-#{color}")
      end
    end
  end
end
