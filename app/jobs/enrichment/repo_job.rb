module Enrichment
  class RepoJob < ApplicationJob
    queue_as :enrich

    sidekiq_options lock: :until_executed,
                    on_conflict: :reject,
                    lock_args_method: ->(args) { [args.first] },
                    lock_ttl: 1.hour.to_i

    def perform(github_id)
      repo = Repository.find_or_initialize_by(github_id: github_id)
      return if repo.persisted? && !repo.stale?

      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      url = repo_url_for(github_id)
      return unless url

      response = Github::Client.new.fetch(url)
      return unless response.status == 200

      repo.update!(
        name:             response.body["name"],
        full_name:        response.body["full_name"],
        url:              response.body["html_url"],
        last_payload:     response.body,
        last_enriched_at: Time.current
      )
    ensure
      ENRICH_LATENCY.observe(Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) if start
    end

    private

    def repo_url_for(github_id)
      RawEvent.joins(:push_event)
              .where(push_events: { repo_github_id: github_id })
              .limit(1)
              .pick(Arel.sql("payload->'repo'->>'url'"))
    end
  end
end
