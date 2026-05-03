module Ingestion
  class Lock
    KEY         = "ingest:lock"
    TTL_SECONDS = 90

    def self.with(redis: Sidekiq.redis_pool, &block)
      acquired = redis.with { |c| c.set(KEY, Process.pid, nx: true, ex: TTL_SECONDS) }
      return :skipped unless acquired

      begin
        block.call
      ensure
        redis.with { |c| c.del(KEY) }
      end
    end
  end
end
