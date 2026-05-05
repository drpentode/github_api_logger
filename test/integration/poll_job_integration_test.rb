require "test_helper"

# End-to-end test for the full poll lifecycle: HTTP → rows → enrichment jobs → poll state.
# Complements poll_job_test.rb (which tests job error paths) by asserting all
# observable outputs of a successful poll in one place.
class PollJobIntegrationTest < ActiveSupport::TestCase
  setup do
    PollState.delete_all
    RawEvent.delete_all
    PushEvent.delete_all
    Sidekiq.redis { |c| c.del(Ingestion::Lock::KEY) }
    Sidekiq.redis { |c| c.del("github:rate_limit") }
    Sidekiq::Worker.clear_all
  end

  test "persists rows, enqueues enrichment jobs, and advances poll state" do
    VCR.use_cassette("events_page_200") do
      Ingestion::PollJob.perform_now
    end

    assert_equal 2, RawEvent.count
    assert_equal 2, PushEvent.count
    assert_equal 4, Sidekiq::Queues["enrich"].size   # ActorJob + RepoJob per event
    assert PollState.global.last_polled_at.present?
    assert_equal '"test-etag-abc123"', PollState.global.last_etag
  end

  test "second run against the same page inserts no new rows" do
    VCR.use_cassette("events_page_200") { Ingestion::PollJob.perform_now }
    Sidekiq::Worker.clear_all

    VCR.use_cassette("events_page_200") { Ingestion::PollJob.perform_now }

    assert_equal 2, RawEvent.count
    assert_equal 2, PushEvent.count
  end

  test "304 response updates poll state without persisting any rows" do
    PollState.global.update!(last_etag: '"test-etag-abc123"')

    VCR.use_cassette("events_page_304") { Ingestion::PollJob.perform_now }

    assert_equal 0, RawEvent.count
    assert PollState.global.last_polled_at.present?
    assert_equal '"test-etag-abc123"', PollState.global.last_etag
  end
end
