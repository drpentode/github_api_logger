require "test_helper"

class MetricsControllerTest < ActionDispatch::IntegrationTest
  test "returns prometheus text format" do
    get "/metrics"

    assert_response :ok
    assert_includes response.headers["Content-Type"], "text/plain"
    assert_includes response.body, "poll_success_total"
    assert_includes response.body, "poll_not_modified_total"
    assert_includes response.body, "rate_limit_remaining"
    assert_includes response.body, "enrich_latency_seconds"
  end
end
