require "test_helper"

class Ingestion::LockTest < ActiveSupport::TestCase
  setup do
    Sidekiq.redis { |c| c.del(Ingestion::Lock::KEY) }
  end

  test "yields block and releases lock" do
    ran = false
    Ingestion::Lock.with { ran = true }
    assert ran
    # lock should be released
    acquired = Sidekiq.redis { |c| c.set(Ingestion::Lock::KEY, "test", nx: true, ex: 5) }
    assert acquired
  end

  test "second concurrent caller receives :skipped" do
    results = []

    Ingestion::Lock.with do
      result = Ingestion::Lock.with { results << :inner }
      results << result
    end

    assert_equal [:skipped], results
    refute_includes results, :inner
  end

  test "lock is released after block raises" do
    assert_raises(RuntimeError) do
      Ingestion::Lock.with { raise "boom" }
    end
    acquired = Sidekiq.redis { |c| c.set(Ingestion::Lock::KEY, "test", nx: true, ex: 5) }
    assert acquired
  end
end
