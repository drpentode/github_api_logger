require "test_helper"

class MirrorAvatarJobTest < ActiveSupport::TestCase
  AVATAR_URL = "https://avatars.githubusercontent.com/u/1234567?v=4"

  setup do
    Actor.delete_all
    @actor = create(:actor, github_id: 1_234_567)
  end

  test "first call downloads and attaches avatar" do
    stub_request(:get, AVATAR_URL)
      .to_return(status: 200, body: "fake-image-bytes",
                 headers: { "content-type" => "image/png", "etag" => '"abc123"' })

    MirrorAvatarJob.perform_now(@actor.id)

    @actor.reload
    assert @actor.avatar.attached?
    assert_equal '"abc123"', @actor.avatar.blob.metadata["upstream_etag"]
  end

  test "second call with unchanged upstream ETag is a no-op" do
    stub_request(:get, AVATAR_URL)
      .to_return(status: 200, body: "fake-image-bytes",
                 headers: { "content-type" => "image/png", "etag" => '"abc123"' })
    MirrorAvatarJob.perform_now(@actor.id)

    # Only HEAD is called on the second run; GET must not be called
    stub_request(:head, AVATAR_URL).to_return(headers: { "etag" => '"abc123"' })

    MirrorAvatarJob.perform_now(@actor.id)

    assert_requested :head, AVATAR_URL, times: 1
    assert_not_requested :get, AVATAR_URL, times: 2
  end

  test "call with changed upstream ETag re-attaches" do
    stub_request(:get, AVATAR_URL)
      .to_return(status: 200, body: "old-image-bytes",
                 headers: { "content-type" => "image/png", "etag" => '"abc123"' })
    MirrorAvatarJob.perform_now(@actor.id)

    stub_request(:head, AVATAR_URL).to_return(headers: { "etag" => '"xyz789"' })
    stub_request(:get, AVATAR_URL)
      .to_return(status: 200, body: "new-image-bytes",
                 headers: { "content-type" => "image/png", "etag" => '"xyz789"' })

    MirrorAvatarJob.perform_now(@actor.id)

    @actor.reload
    assert @actor.avatar.attached?
    assert_equal '"xyz789"', @actor.avatar.blob.metadata["upstream_etag"]
  end
end
