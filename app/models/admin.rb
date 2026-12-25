# frozen_string_literal: true

# Models for the operator pages (AdminController): things only the Gather team uses, such as
# announcements to every admin. Models that also affect regular users (FeatureFlag, Domain) live elsewhere.
module Admin
  def self.table_name_prefix
    "admin_"
  end
end
