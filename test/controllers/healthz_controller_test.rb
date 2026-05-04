require "test_helper"

class HealthzControllerTest < ActionDispatch::IntegrationTest
  test "returns 503 when never polled" do
    PollState.delete_all

    get "/healthz"

    assert_response :service_unavailable
    json = response.parsed_body
    assert_equal false, json["fresh"]
    assert_nil json["last_polled_at"]
  end

  test "returns 503 when last poll is stale" do
    PollState.global.update!(last_polled_at: 10.minutes.ago)

    get "/healthz"

    assert_response :service_unavailable
    assert_equal false, response.parsed_body["fresh"]
  end

  test "returns 200 when recently polled" do
    PollState.global.update!(last_polled_at: 1.minute.ago)

    get "/healthz"

    assert_response :ok
    assert_equal true, response.parsed_body["fresh"]
  end
end
