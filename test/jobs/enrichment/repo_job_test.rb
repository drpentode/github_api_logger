require "test_helper"

class Enrichment::RepoJobTest < ActiveSupport::TestCase
  setup do
    Repository.delete_all
    raw = create(:raw_event, github_event_id: "40000000001")
    create(:push_event, github_event_id: "40000000001", raw_event: raw, repo_github_id: 1_296_269)
  end

  test "first run fetches from API and persists repository" do
    VCR.use_cassette("repo_enrichment_200") do
      Enrichment::RepoJob.perform_now(1_296_269)
    end

    repo = Repository.find_by!(github_id: 1_296_269)
    assert_equal "Hello-World",            repo.name
    assert_equal "octocat/Hello-World",    repo.full_name
    assert_equal "https://github.com/octocat/Hello-World", repo.url
    assert repo.last_enriched_at.present?
  end

  test "second run within TTL is a no-op" do
    VCR.use_cassette("repo_enrichment_200") do
      Enrichment::RepoJob.perform_now(1_296_269)
    end

    enriched_at = Repository.find_by!(github_id: 1_296_269).last_enriched_at

    Enrichment::RepoJob.perform_now(1_296_269)

    assert_equal enriched_at, Repository.find_by!(github_id: 1_296_269).last_enriched_at
  end

  test "stale repository is re-enriched after TTL" do
    VCR.use_cassette("repo_enrichment_200") do
      Enrichment::RepoJob.perform_now(1_296_269)
    end

    Repository.find_by!(github_id: 1_296_269).update!(last_enriched_at: 25.hours.ago)

    VCR.use_cassette("repo_enrichment_200") do
      Enrichment::RepoJob.perform_now(1_296_269)
    end

    assert_equal 1, Repository.count
    assert Repository.find_by!(github_id: 1_296_269).last_enriched_at > 24.hours.ago
  end
end
