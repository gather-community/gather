# frozen_string_literal: true

# The community's own public website, if it has one, linked from its public texting page. Optional, and
# separate from `website`, which is always the texting page itself (the brand's website at Telnyx).
class AddCommunityWebsiteToMessagingRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :messaging_registrations, :community_website, :string, limit: 100
  end
end
