# frozen_string_literal: true

# == Schema Information
#
# Table name: calendar_eventlet_charges
#
#  id               :bigint           not null, primary key
#  cluster_id       :bigint           not null
#  created_at       :datetime         not null
#  eventlet_id      :bigint           not null
#  occurrence_start :datetime
#  transaction_id   :bigint
#
module Calendars
  # Records that a booking (or one occurrence of a recurring one) has been charged, so it's never charged
  # twice. occurrence_start is the occurrence's scheduled start, or nil for a booking that doesn't repeat.
  # The transaction is nil if a biller deleted it, and the row still stops the booking being charged again.
  class EventletCharge < ApplicationRecord
    acts_as_tenant :cluster

    belongs_to :eventlet, class_name: "Calendars::Eventlet", inverse_of: :charges
    belongs_to :charge_transaction, class_name: "Billing::Transaction", foreign_key: :transaction_id,
      inverse_of: :calendar_eventlet_charge
  end
end
