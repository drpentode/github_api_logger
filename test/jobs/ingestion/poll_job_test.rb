require "test_helper"

class Ingestion::PollJobTest < ActiveSupport::TestCase
  setup do
    Sidekiq.redis { |c| c.del(Ingestion::Lock::KEY) }
    Sidekiq.redis { |c| c.del("github:rate_limit") }
    PollState.delete_all
    RawEvent.delete_all
    PushEvent.delete_all
  end

  test "processes push events and persists rows" do
    VCR.use_cassette("events_page_200") do
      Ingestion::PollJob.perform_now
    end

    assert_equal 2, RawEvent.count
    assert_equal 2, PushEvent.count
    assert PollState.global.last_polled_at.present?
    assert_equal '"test-etag-abc123"', PollState.global.last_etag
  end

  test "running twice produces no new rows" do
    VCR.use_cassette("events_page_200") do
      Ingestion::PollJob.perform_now
    end

    VCR.use_cassette("events_page_200") do
      Ingestion::PollJob.perform_now
    end

    assert_equal 2, RawEvent.count
    assert_equal 2, PushEvent.count
  end

  test "reschedules job on rate limit exceeded without raising" do
    Sidekiq.redis { |c| c.hset("github:rate_limit", "remaining", 0, "reset_at", 1.hour.from_now.to_i) }

    assert_nothing_raised { Ingestion::PollJob.perform_now }
  ensure
    Sidekiq.redis { |c| c.del("github:rate_limit") }
  end

  test "304 response skips processing and still updates poll state" do
    PollState.global.update!(last_etag: '"test-etag-abc123"')

    VCR.use_cassette("events_page_304") do
      Ingestion::PollJob.perform_now
    end

    assert_equal 0, RawEvent.count
    assert PollState.global.last_polled_at.present?
  end
end
