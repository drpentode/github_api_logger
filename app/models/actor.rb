class Actor < ApplicationRecord
  has_one_attached :avatar

  ENRICHMENT_TTL = 24.hours

  def stale?(now: Time.current)
    last_enriched_at.nil? || last_enriched_at < now - ENRICHMENT_TTL
  end
end
