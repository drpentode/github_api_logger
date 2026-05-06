module Enrichment
  class ActorJob < ApplicationJob
    queue_as :enrich

    sidekiq_options lock: :until_executed,
                    on_conflict: :reject,
                    lock_args_method: ->(args) { [args.first] },
                    lock_ttl: 1.hour.to_i

    def perform(github_id)
      actor = Actor.find_by(github_id: github_id)
      return if actor && !actor.stale?

      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      login = login_for(github_id)
      response = Github::Client.new.fetch("https://api.github.com/users/#{CGI.escape(login)}")
      return unless response.status == 200

      result = Actor.upsert_all(
        [{
          github_id:        github_id,
          login:            response.body["login"],
          display_login:    response.body["name"],
          avatar_url:       response.body["avatar_url"],
          last_enriched_at: Time.current
        }],
        unique_by: :github_id,
        returning: %w[id]
      )
      actor_id = result.rows.flatten.first
      MirrorAvatarJob.perform_later(actor_id) if response.body["avatar_url"].present?
    ensure
      ENRICH_LATENCY.observe(Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) if start
    end

    private

    def login_for(github_id)
      RawEvent.joins(:push_event)
              .where(push_events: { actor_github_id: github_id })
              .limit(1)
              .pick(Arel.sql("payload->'actor'->>'login'"))
              .presence || github_id.to_s
    end
  end
end
