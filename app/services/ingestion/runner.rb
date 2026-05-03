module Ingestion
  module Runner
    module_function

    def persist(event)
      ActiveRecord::Base.transaction do
        raw = RawEvent.upsert_all(
          [{
            github_event_id: event["id"],
            event_type:      event["type"],
            payload:         event,
            etag:            event["etag"],
            fetched_at:      Time.current
          }],
          unique_by: :github_event_id,
          returning: %w[id]
        ).rows.flatten.first

        push_attrs = PayloadProjector.project(event).merge(raw_event_id: raw)
        PushEvent.upsert_all([push_attrs], unique_by: :github_event_id)
      end

      Enrichment::ActorJob.perform_later(event.dig("actor", "id"))
      Enrichment::RepoJob.perform_later(event.dig("repo", "id"))
    rescue => e
      Rails.logger.error(event: "persist", error: e.class.name, message: e.message, github_event_id: event["id"])
      raise
    end
  end
end
