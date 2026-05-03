module Github
  module Middleware
    class RateLimitState < Faraday::Middleware
      KEY = "github:rate_limit"

      def on_complete(env)
        remaining = env.response_headers["x-ratelimit-remaining"]&.to_i
        reset_at  = env.response_headers["x-ratelimit-reset"]&.to_i
        return unless remaining && reset_at

        Sidekiq.redis { |c| c.hset(KEY, "remaining", remaining, "reset_at", reset_at) }
        RATE_LIMIT_REMAINING.set(remaining)
      end
    end
  end
end
