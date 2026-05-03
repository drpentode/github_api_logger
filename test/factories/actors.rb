FactoryBot.define do
  factory :actor do
    sequence(:github_id) { |n| 1_000_000 + n }
    login         { "user#{github_id}" }
    display_login { "User #{github_id}" }
    avatar_url    { "https://avatars.githubusercontent.com/u/#{github_id}?v=4" }
    last_enriched_at { Time.current }
  end
end
