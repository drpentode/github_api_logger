class PushEvent < ApplicationRecord
  belongs_to :raw_event
  belongs_to :actor,      foreign_key: :actor_github_id, primary_key: :github_id, optional: true
  belongs_to :repository, foreign_key: :repo_github_id,  primary_key: :github_id, optional: true

  validates :github_event_id, :repo_github_id, :push_id, :ref, :head_sha, :before_sha, :occurred_at, presence: true

  scope :recent, ->(limit = 100) { order(occurred_at: :desc).limit(limit) }
end
