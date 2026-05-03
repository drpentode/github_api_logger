require "test_helper"

class Github::ClientTest < ActiveSupport::TestCase
  test "200 response returns parsed body and rate limit headers" do
    VCR.use_cassette("events_page_200") do
      response = Github::Client.new.events
      assert_equal 200, response.status
      assert_equal 3, response.body.size
      assert_equal 58, response.rate_remaining
      assert_equal '"test-etag-abc123"', response.etag
    end
  end

  test "304 response returns not-modified status" do
    VCR.use_cassette("events_page_304") do
      response = Github::Client.new.events(etag: '"test-etag-abc123"')
      assert_equal 304, response.status
      assert_predicate response.body.to_s, :empty?
    end
  end
end
