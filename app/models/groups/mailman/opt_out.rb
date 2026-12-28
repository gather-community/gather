# frozen_string_literal: true

# == Schema Information
#
# Table name: group_mailman_opt_outs
#
#  id         :bigint           not null, primary key
#  cluster_id :bigint           not null
#  created_at :datetime         not null
#  list_id    :bigint           not null
#  updated_at :datetime         not null
#  user_id    :bigint           not null
#
module Groups
  module Mailman
    # Records that a member of a group doesn't want its email list's mail. They stay in the group, so
    # they keep everything else the group gives them, and they can still send to the list.
    class OptOut < ApplicationRecord
      include Wisper.model

      acts_as_tenant :cluster

      belongs_to :list, inverse_of: :opt_outs
      belongs_to :user, class_name: "::User", inverse_of: :group_mailman_opt_outs
    end
  end
end
