module Ingestion
  class PollJob < ApplicationJob
    queue_as :ingest

    def perform
      Thread.current[:correlation_id] = SecureRandom.uuid

      Ingestion::Lock.with do
        state    = PollState.global
        client   = Github::Client.new
        response = client.events(etag: state.last_etag)

        case response.status
        when 304
          POLL_NOT_MODIFIED_TOTAL.increment
          Rails.logger.info(event: "poll", outcome: "not_modified")
        when 200
          POLL_SUCCESS_TOTAL.increment
          process_page(response.body, state)
        else
          Rails.logger.warn(event: "poll", outcome: "unexpected_status", status: response.status)
        end

        state.record_poll!(
          etag:            response.etag,
          last_event_id:   nil,
          rate_remaining:  response.rate_remaining,
          rate_reset_at:   response.rate_reset_at
        )
      end
    ensure
      Thread.current[:correlation_id] = nil
    end

    private

    def process_page(events, state)
      pushes = events.select { |e| e["type"] == "PushEvent" }
      Rails.logger.info(event: "poll", outcome: "ok", events_seen: events.size, pushes: pushes.size)

      pushes.each do |event|
        Ingestion::Runner.persist(event)
      rescue => e
        Rails.logger.error(event: "persist_skipped", error: e.class.name, message: e.message, github_event_id: event["id"])
      end

      state.last_seen_event_id = events.first&.dig("id")
    end
  end
end
