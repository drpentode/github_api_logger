require "test_helper"

class Github::Middleware::RateLimitStateTest < ActiveSupport::TestCase
  FakeEnv = Struct.new(:response_headers, keyword_init: false)

  setup    { Sidekiq.redis { |c| c.del(Github::Middleware::RateLimitState::KEY) } }
  teardown { Sidekiq.redis { |c| c.del(Github::Middleware::RateLimitState::KEY) } }

  test "writes remaining and reset_at to Redis when headers are present" do
    reset_at = 1.hour.from_now.to_i
    env = FakeEnv.new("x-ratelimit-remaining" => "42", "x-ratelimit-reset" => reset_at.to_s)

    Github::Middleware::RateLimitState.new(->(_) {}).on_complete(env)

    state = Sidekiq.redis { |c| c.hgetall(Github::Middleware::RateLimitState::KEY) }
    assert_equal "42",          state["remaining"]
    assert_equal reset_at.to_s, state["reset_at"]
  end

  test "skips Redis write when rate limit headers are absent" do
    env = FakeEnv.new({})

    Github::Middleware::RateLimitState.new(->(_) {}).on_complete(env)

    state = Sidekiq.redis { |c| c.hgetall(Github::Middleware::RateLimitState::KEY) }
    assert_empty state
  end

  test "skips Redis write when only one header is present" do
    env = FakeEnv.new("x-ratelimit-remaining" => "10")

    Github::Middleware::RateLimitState.new(->(_) {}).on_complete(env)

    state = Sidekiq.redis { |c| c.hgetall(Github::Middleware::RateLimitState::KEY) }
    assert_empty state
  end
end
