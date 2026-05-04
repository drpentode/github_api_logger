require "test_helper"

class Github::Middleware::TokenBucketTest < ActiveSupport::TestCase
  setup    { Sidekiq.redis { |c| c.del("github:rate_limit") } }
  teardown { Sidekiq.redis { |c| c.del("github:rate_limit") } }

  test "raises RateLimitExceeded when remaining is zero and reset is in the future" do
    reset_at = 1.hour.from_now.to_i
    Sidekiq.redis { |c| c.hset("github:rate_limit", "remaining", 0, "reset_at", reset_at) }

    middleware = Github::Middleware::TokenBucket.new(->(_env) { raise "should not reach app" })

    error = assert_raises(Github::RateLimitExceeded) { middleware.call({}) }
    assert_equal Time.at(reset_at).to_i, error.retry_at.to_i
  end

  test "passes through when remaining is non-zero" do
    Sidekiq.redis { |c| c.hset("github:rate_limit", "remaining", 5, "reset_at", 1.hour.from_now.to_i) }

    called = false
    Github::Middleware::TokenBucket.new(->(_env) { called = true }).call({})
    assert called
  end

  test "passes through when reset_at is in the past even if remaining is zero" do
    Sidekiq.redis { |c| c.hset("github:rate_limit", "remaining", 0, "reset_at", 1.hour.ago.to_i) }

    called = false
    Github::Middleware::TokenBucket.new(->(_env) { called = true }).call({})
    assert called
  end
end
