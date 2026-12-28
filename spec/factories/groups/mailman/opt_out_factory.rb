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
FactoryBot.define do
  factory :group_mailman_opt_out, class: "Groups::Mailman::OptOut" do
    association :list, factory: :group_mailman_list
    user
  end
end
