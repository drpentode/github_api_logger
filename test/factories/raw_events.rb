FactoryBot.define do
  factory :raw_event do
    sequence(:github_event_id) { |n| "4000000000#{n}" }
    event_type { "PushEvent" }
    payload    { JSON.parse(File.read(Rails.root.join("test/fixtures/files/push_event.json"))) }
    fetched_at { Time.current }
  end
end
