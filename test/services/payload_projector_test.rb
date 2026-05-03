require "test_helper"

class PayloadProjectorTest < ActiveSupport::TestCase
  setup do
    @event = JSON.parse(File.read(Rails.root.join("test/fixtures/files/push_event.json")))
  end

  test "projects all required fields from fixture" do
    result = PayloadProjector.project(@event)

    assert_equal "40000000001",                                   result[:github_event_id]
    assert_equal 1_296_269,                                       result[:repo_github_id]
    assert_equal 987_654_321,                                     result[:push_id]
    assert_equal "refs/heads/main",                               result[:ref]
    assert_equal "abc123def456abc123def456abc123def456abc1",      result[:head_sha]
    assert_equal "def456abc123def456abc123def456abc123def4",      result[:before_sha]
    assert_equal 1_234_567,                                       result[:actor_github_id]
    assert_equal Time.iso8601("2026-05-03T19:00:00Z"),            result[:occurred_at]
  end

  test "raises KeyError when required payload field is missing" do
    @event["payload"].delete("push_id")
    assert_raises(KeyError) { PayloadProjector.project(@event) }
  end

  test "raises KeyError when top-level id is missing" do
    @event.delete("id")
    assert_raises(KeyError) { PayloadProjector.project(@event) }
  end
end
