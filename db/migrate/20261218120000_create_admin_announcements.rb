# frozen_string_literal: true

# Announcements that Gather operators send to every admin in every cluster, by email and as a post on
# the support forum. Not tenant-scoped: they span clusters, like community signups.
class CreateAdminAnnouncements < ActiveRecord::Migration[8.1]
  def change
    create_table(:admin_announcements) do |t|
      t.string(:subject, null: false, limit: 200)
      t.text(:body, null: false)
      t.string(:status, null: false, default: "draft")
      t.boolean(:test_mode, null: false, default: false)
      t.references(:sender, foreign_key: {to_table: :users}, index: true)
      # How the sender signs off, e.g. "Tom S.", fixed when the announcement is written so it doesn't
      # change if the sender's name does, or if they're deleted.
      t.string(:signature, null: false, limit: 255)
      t.integer(:recipient_count)
      t.datetime(:sent_at)
      t.string(:forum_post_url, limit: 2048)
      t.text(:error_message)
      t.timestamps
    end

    add_check_constraint(:admin_announcements,
      "status IN ('draft', 'pending', 'sent', 'sent_email_only', 'error')",
      name: "admin_announcements_status_enum")
    add_check_constraint(:admin_announcements, "length(body) <= 20000",
      name: "admin_announcements_body_length")
  end
end
