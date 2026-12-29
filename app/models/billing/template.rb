# frozen_string_literal: true

# == Schema Information
#
# Table name: billing_templates
#
#  id           :bigint           not null, primary key
#  cluster_id   :bigint           not null
#  built_in_type_id :string(16)
#  community_id :bigint           not null
#  created_at   :datetime         not null
#  description  :string(255)      not null
#  type_id      :bigint
#  updated_at   :datetime         not null
#  value        :decimal(10, 2)   not null
#
module Billing
  # Represents a template of a transaction from which transactions can be created.
  class Template < ApplicationRecord
    include Transactable

    acts_as_tenant :cluster

    belongs_to :community, inverse_of: :billing_templates
    has_many :template_member_types, class_name: "Billing::TemplateMemberType",
                                     inverse_of: :template, dependent: :destroy
    has_many :member_types, class_name: "People::MemberType", through: :template_member_types

    scope :in_community, ->(c) { where(community: c) }
    scope :by_description, -> { alpha_order(:description) }

    normalize_attributes :description

    # Templates hold a single amount, so they can't use a type that's priced per unit.
    validate :type_has_no_unit

    def households
      member_types.map(&:households).flatten.uniq.sort_by(&:name)
    end

    def apply
      households.each do |household|
        account = Billing::AccountManager.instance.account_for(household_id: household.id,
                                                               community_id: community.id)
        Billing::Transaction.create!(account: account,
                                     type: type,
                                     value: value,
                                     description: description,
                                     incurred_on: Time.zone.today)
      end
    end

    private

    def transactable_community_id
      community_id
    end

    def type_has_no_unit
      errors.add(:type_key, :has_unit) if type&.unit?
    end
  end
end
