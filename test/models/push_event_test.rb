require "test_helper"

class PushEventTest < ActiveSupport::TestCase
  setup do
    @raw = create(:raw_event)
  end

  test "valid with all required fields" do
    assert_predicate build(:push_event, raw_event: @raw), :valid?
  end

  test "invalid without github_event_id" do
    assert_not build(:push_event, raw_event: @raw, github_event_id: nil).valid?
  end

  test "invalid without repo_github_id" do
    assert_not build(:push_event, raw_event: @raw, repo_github_id: nil).valid?
  end

  test "invalid without push_id" do
    assert_not build(:push_event, raw_event: @raw, push_id: nil).valid?
  end

  test "invalid without ref" do
    assert_not build(:push_event, raw_event: @raw, ref: nil).valid?
  end

  test "invalid without head_sha" do
    assert_not build(:push_event, raw_event: @raw, head_sha: nil).valid?
  end

  test "invalid without before_sha" do
    assert_not build(:push_event, raw_event: @raw, before_sha: nil).valid?
  end

  test "invalid without occurred_at" do
    assert_not build(:push_event, raw_event: @raw, occurred_at: nil).valid?
  end

  test "actor_github_id is optional" do
    assert_predicate build(:push_event, raw_event: @raw, actor_github_id: nil), :valid?
  end

  test "github_event_id must be unique at the database level" do
    create(:push_event, raw_event: @raw, github_event_id: "pe_unique123")
    raw2 = create(:raw_event, github_event_id: "raw_unique2")
    assert_raises(ActiveRecord::RecordNotUnique) do
      create(:push_event, raw_event: raw2, github_event_id: "pe_unique123")
    end
  end

  test "recent scope orders by occurred_at descending" do
    older = create(:push_event, github_event_id: "pe_older", occurred_at: 2.hours.ago)
    raw2 = create(:raw_event, github_event_id: "raw_newer")
    newer = create(:push_event, github_event_id: "pe_newer", raw_event: raw2, occurred_at: 1.hour.ago)

    results = PushEvent.recent
    assert_equal newer.id, results.first.id
    assert_equal older.id, results.last.id
  end

  test "recent scope limits results" do
    3.times do |i|
      raw = create(:raw_event, github_event_id: "raw_limit_#{i}")
      create(:push_event, github_event_id: "pe_limit_#{i}", raw_event: raw)
    end
    assert_equal 2, PushEvent.recent(2).count
  end
end
