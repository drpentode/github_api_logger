require "test_helper"

class ActorTest < ActiveSupport::TestCase
  test "stale? is true when never enriched" do
    actor = build(:actor, last_enriched_at: nil)
    assert_predicate actor, :stale?
  end

  test "stale? is false when enriched recently" do
    actor = build(:actor, last_enriched_at: 1.hour.ago)
    assert_not actor.stale?
  end

  test "stale? is true when enriched more than 24 hours ago" do
    actor = build(:actor, last_enriched_at: 25.hours.ago)
    assert_predicate actor, :stale?
  end

  test "stale? accepts a custom now for deterministic testing" do
    fixed_now = Time.current
    actor = build(:actor, last_enriched_at: fixed_now - 23.hours)
    assert_not actor.stale?(now: fixed_now)
    assert actor.stale?(now: fixed_now + 2.hours)
  end
end
