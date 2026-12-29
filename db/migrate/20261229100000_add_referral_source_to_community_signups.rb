# frozen_string_literal: true

# An optional answer to "How did you hear about Gather?" on the community signup form.
class AddReferralSourceToCommunitySignups < ActiveRecord::Migration[8.1]
  def change
    add_column(:community_signups, :referral_source, :string, limit: 64)
  end
end
