module Github
  class RateLimitExceeded < StandardError
    attr_reader :retry_at

    def initialize(retry_at:)
      @retry_at = retry_at
      super("rate limit exceeded; retry at #{retry_at.iso8601}")
    end
  end

  module Middleware
    class TokenBucket < Faraday::Middleware
      def call(env)
        state = Sidekiq.redis { |c| c.hgetall("github:rate_limit") }
        if state["remaining"].to_i.zero? && state["reset_at"].to_i > Time.now.to_i
          raise Github::RateLimitExceeded.new(retry_at: Time.at(state["reset_at"].to_i))
        end
        @app.call(env)
      end
    end
  end
end
