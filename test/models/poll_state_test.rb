require "test_helper"

class PollStateTest < ActiveSupport::TestCase
  setup { PollState.delete_all }

  test "global creates a row on first call" do
    assert_difference "PollState.count", 1 do
      PollState.global
    end
  end

  test "global returns the same row on subsequent calls" do
    first  = PollState.global
    second = PollState.global
    assert_equal first.id, second.id
    assert_equal 1, PollState.count
  end

  test "record_poll! updates all fields when etag and last_event_id are provided" do
    state    = PollState.global
    reset_at = 1.hour.from_now
    state.record_poll!(etag: '"abc"', last_event_id: "99", rate_remaining: 50, rate_reset_at: reset_at)

    state.reload
    assert_equal '"abc"', state.last_etag
    assert_equal "99",    state.last_seen_event_id
    assert_equal 50,      state.rate_remaining
    assert_in_delta reset_at.to_i, state.rate_reset_at.to_i, 1
    assert state.last_polled_at.present?
  end

  test "record_poll! preserves existing etag and last_seen_event_id when called with nils" do
    state = PollState.global
    state.update!(last_etag: '"original"', last_seen_event_id: "77")
    reset_at = 1.hour.from_now

    state.record_poll!(etag: nil, last_event_id: nil, rate_remaining: 30, rate_reset_at: reset_at)

    state.reload
    assert_equal '"original"', state.last_etag
    assert_equal "77",         state.last_seen_event_id
    assert_equal 30,           state.rate_remaining
    assert state.last_polled_at.present?
  end
end
