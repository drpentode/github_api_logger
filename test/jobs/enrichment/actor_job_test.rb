require "test_helper"

class Enrichment::ActorJobTest < ActiveSupport::TestCase
  setup do
    Actor.delete_all
    raw = create(:raw_event, github_event_id: "40000000001")
    create(:push_event, github_event_id: "40000000001", raw_event: raw, actor_github_id: 1_234_567)
  end

  test "first run fetches from API and persists actor" do
    VCR.use_cassette("actor_enrichment_200") do
      Enrichment::ActorJob.perform_now(1_234_567)
    end

    actor = Actor.find_by!(github_id: 1_234_567)
    assert_equal "octocat",       actor.login
    assert_equal "The Octocat",   actor.display_login
    assert actor.avatar_url.present?
    assert actor.last_enriched_at.present?
  end

  test "second run within TTL is a no-op" do
    VCR.use_cassette("actor_enrichment_200") do
      Enrichment::ActorJob.perform_now(1_234_567)
    end

    enriched_at = Actor.find_by!(github_id: 1_234_567).last_enriched_at

    # No HTTP cassette needed — job returns early
    Enrichment::ActorJob.perform_now(1_234_567)

    assert_equal enriched_at, Actor.find_by!(github_id: 1_234_567).last_enriched_at
  end

  test "stale actor is re-enriched after TTL" do
    VCR.use_cassette("actor_enrichment_200") do
      Enrichment::ActorJob.perform_now(1_234_567)
    end

    Actor.find_by!(github_id: 1_234_567).update!(last_enriched_at: 25.hours.ago)

    VCR.use_cassette("actor_enrichment_200") do
      Enrichment::ActorJob.perform_now(1_234_567)
    end

    assert_equal 1, Actor.count
    assert Actor.find_by!(github_id: 1_234_567).last_enriched_at > 24.hours.ago
  end
end
