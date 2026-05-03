FactoryBot.define do
  factory :repository do
    sequence(:github_id) { |n| 2_000_000 + n }
    name         { "repo-#{github_id}" }
    full_name    { "owner/repo-#{github_id}" }
    url          { "https://github.com/owner/repo-#{github_id}" }
    last_payload { {} }
    last_enriched_at { Time.current }
  end
end
