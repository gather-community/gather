# frozen_string_literal: true

module Communities
  class SignupDecorator < ApplicationDecorator
    delegate_all

    # New ones are waiting for review, so they stand out. Creating is in progress.
    STATUS_LABEL_CLASSES = {new: "warning", creating: "info", created: "success", denied: "default",
                            failed: "danger"}.freeze

    def status_label
      h.content_tag(:span, h.t("simple_form.options.communities_signup.status.#{status}"),
        class: "label label-#{STATUS_LABEL_CLASSES.fetch(status.to_sym)}")
    end
  end
end
