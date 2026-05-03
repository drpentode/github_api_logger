class RawEvent < ApplicationRecord
  has_one :push_event, dependent: :restrict_with_exception
  validates :github_event_id, :event_type, :payload, :fetched_at, presence: true
end
