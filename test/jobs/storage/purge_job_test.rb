require "test_helper"

class Storage::PurgeJobTest < ActiveSupport::TestCase
  setup do
    Actor.delete_all
    PushEvent.delete_all
    RawEvent.delete_all
  end

  teardown { Sidekiq::Testing.fake! }

  test "purges avatars for stale actors with no recent push events" do
    actor = create(:actor, github_id: 77777, last_enriched_at: 31.days.ago)
    actor.avatar.attach(io: StringIO.new("img"), filename: "77777.png", content_type: "image/png")
    assert actor.avatar.attached?

    Sidekiq::Testing.inline!
    Storage::PurgeJob.perform_now
    Sidekiq::Testing.fake!

    assert_not Actor.find(actor.id).avatar.attached?
  end

  test "does not purge avatars for actors with recent push events" do
    actor = create(:actor, github_id: 88888, last_enriched_at: 31.days.ago)
    actor.avatar.attach(io: StringIO.new("img"), filename: "88888.png", content_type: "image/png")
    raw = create(:raw_event, github_event_id: "recent_push_88888")
    create(:push_event, raw_event: raw, github_event_id: "recent_push_88888",
           actor_github_id: 88888, occurred_at: 1.day.ago)

    Sidekiq::Testing.inline!
    Storage::PurgeJob.perform_now
    Sidekiq::Testing.fake!

    assert Actor.find(actor.id).avatar.attached?
  end

  test "does not purge avatars for recently enriched actors" do
    actor = create(:actor, github_id: 99999, last_enriched_at: 1.day.ago)
    actor.avatar.attach(io: StringIO.new("img"), filename: "99999.png", content_type: "image/png")

    Sidekiq::Testing.inline!
    Storage::PurgeJob.perform_now
    Sidekiq::Testing.fake!

    assert Actor.find(actor.id).avatar.attached?
  end
end
