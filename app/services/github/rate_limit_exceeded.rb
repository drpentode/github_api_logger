module Github
  class RateLimitExceeded < StandardError
    attr_reader :retry_at

    def initialize(retry_at:)
      @retry_at = retry_at
      super("rate limit exceeded; retry at #{retry_at.iso8601}")
    end
  end
end
