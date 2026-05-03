require "test_helper"

class RawEventTest < ActiveSupport::TestCase
  test "valid with all required fields" do
    raw = build(:raw_event)
    assert_predicate raw, :valid?
  end

  test "invalid without github_event_id" do
    raw = build(:raw_event, github_event_id: nil)
    assert_not raw.valid?
    assert_includes raw.errors[:github_event_id], "can't be blank"
  end

  test "invalid without event_type" do
    raw = build(:raw_event, event_type: nil)
    assert_not raw.valid?
  end

  test "invalid without payload" do
    raw = build(:raw_event, payload: nil)
    assert_not raw.valid?
  end

  test "invalid without fetched_at" do
    raw = build(:raw_event, fetched_at: nil)
    assert_not raw.valid?
  end

  test "github_event_id must be unique at the database level" do
    create(:raw_event, github_event_id: "unique123")
    assert_raises(ActiveRecord::RecordNotUnique) do
      create(:raw_event, github_event_id: "unique123")
    end
  end
end
