# frozen_string_literal: true

# When Telnyx verified the community's brand, shown on the texting settings page's progress bar.
class AddBrandVerifiedAtToMessagingRegistrations < ActiveRecord::Migration[8.1]
  def change
    add_column :messaging_registrations, :brand_verified_at, :datetime
  end
end
