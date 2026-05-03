require "test_helper"

class EventsControllerTest < ActionDispatch::IntegrationTest
  setup do
    RawEvent.delete_all
    PushEvent.delete_all

    raw = create(:raw_event, github_event_id: "40000000001")
    @event = create(:push_event,
      github_event_id: "40000000001",
      raw_event: raw,
      occurred_at: Time.iso8601("2026-05-03T19:00:00Z"))
  end

  test "GET /events returns list of push events" do
    get "/events"

    assert_response :ok
    json = response.parsed_body
    assert_equal 1, json.size

    first = json.first
    assert_equal "40000000001",  first["github_event_id"]
    assert_equal 1_296_269,      first["repo_github_id"]
    assert_equal 987_654_321,    first["push_id"]
    assert_equal "refs/heads/main", first["ref"]
    assert_equal "abc123def456abc123def456abc123def456abc1", first["head_sha"]
    assert_equal "def456abc123def456abc123def456abc123def4", first["before_sha"]
    assert first["occurred_at"].present?
  end

  test "GET /events respects limit param" do
    raw2 = create(:raw_event, github_event_id: "40000000002")
    create(:push_event, github_event_id: "40000000002", raw_event: raw2)

    get "/events", params: { limit: 1 }

    assert_response :ok
    assert_equal 1, response.parsed_body.size
  end

  test "GET /events/:id returns structured and raw payload" do
    get "/events/40000000001"

    assert_response :ok
    json = response.parsed_body
    assert json.key?("structured")
    assert json.key?("raw")
    assert_equal "40000000001", json["structured"]["github_event_id"]
    assert_equal "PushEvent",   json["raw"]["type"]
  end

  test "GET /events/:id returns 404 for unknown id" do
    get "/events/doesnotexist"
    assert_response :not_found
  end
end
