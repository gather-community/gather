# frozen_string_literal: true

# Announcements that Gather operators send to users with chosen roles in every cluster, as a post on the
# support forum and by email. Not tenant-scoped: they span clusters, like community signups.
class CreateAdminAnnouncements < ActiveRecord::Migration[8.1]
  def change
    create_table(:admin_announcements) do |t|
      t.string(:subject, null: false, limit: 200)
      t.text(:body, null: false)
      t.string(:status, null: false, default: "draft")
      t.boolean(:test_mode, null: false, default: false)
      # What it's about, which decides the notification kind: functionality (can be turned off) or legal.
      t.string(:kind, null: false, default: "functionality")
      # Role names whose holders get it, or "all_users".
      t.string(:recipient_roles, array: true, null: false, default: [])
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
      "status IN ('draft', 'pending', 'sent', 'error')",
      name: "admin_announcements_status_enum")
    add_check_constraint(:admin_announcements, "length(body) <= 20000",
      name: "admin_announcements_body_length")
    add_check_constraint(:admin_announcements, "kind IN ('functionality', 'legal')",
      name: "admin_announcements_kind_enum")
  end
end
