require "test_helper"

class IdempotencyTest < ActiveSupport::TestCase
  setup do
    RawEvent.delete_all
    PushEvent.delete_all
    Sidekiq::Worker.clear_all
  end

  test "persisting the same event twice produces no extra rows" do
    event = JSON.parse(file_fixture("push_event.json").read)

    Ingestion::Runner.persist(event)
    assert_equal 1, RawEvent.count
    assert_equal 1, PushEvent.count

    Ingestion::Runner.persist(event)
    assert_equal 1, RawEvent.count
    assert_equal 1, PushEvent.count
  end

  test "enrichment jobs are enqueued on each persist even when rows are not re-inserted" do
    event = JSON.parse(file_fixture("push_event.json").read)

    Ingestion::Runner.persist(event)
    enrich_queue = Sidekiq::Queues["enrich"]
    assert_equal 2, enrich_queue.size

    Ingestion::Runner.persist(event)
    assert_equal 4, enrich_queue.size
  end
end
