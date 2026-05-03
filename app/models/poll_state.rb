class PollState < ApplicationRecord
  GLOBAL = "global"

  def self.global
    find_or_create_by!(name: GLOBAL)
  end

  def record_poll!(etag:, last_event_id:, rate_remaining:, rate_reset_at:)
    update!(
      last_etag: etag || last_etag,
      last_seen_event_id: last_event_id || last_seen_event_id,
      rate_remaining: rate_remaining,
      rate_reset_at: rate_reset_at,
      last_polled_at: Time.current
    )
  end
end
