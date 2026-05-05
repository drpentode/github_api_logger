module Storage
  class PurgeJob < ApplicationJob
    queue_as :avatars

    def perform
      cutoff = 30.days.ago
      stale_ids = Actor.where(
        "last_enriched_at < ? AND github_id NOT IN " \
        "(SELECT actor_github_id FROM push_events WHERE occurred_at > ? AND actor_github_id IS NOT NULL)",
        cutoff, cutoff
      ).pluck(:id)
      Actor.where(id: stale_ids).find_each { |a| a.avatar.purge_later }
    end
  end
end
