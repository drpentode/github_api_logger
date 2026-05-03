FactoryBot.define do
  factory :push_event do
    association :raw_event

    sequence(:github_event_id) { |n| "4000000000#{n}" }
    repo_github_id  { 1_296_269 }
    push_id         { 987_654_321 }
    ref             { "refs/heads/main" }
    head_sha        { "abc123def456abc123def456abc123def456abc1" }
    before_sha      { "def456abc123def456abc123def456abc123def4" }
    actor_github_id { 1_234_567 }
    occurred_at     { Time.current }
  end
end
