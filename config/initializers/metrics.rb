require Rails.root.join("app/services/metrics")

POLL_SUCCESS_TOTAL      = Metrics::Counter.new("poll_success_total")
POLL_NOT_MODIFIED_TOTAL = Metrics::Counter.new("poll_not_modified_total")
ENRICH_LATENCY          = Metrics::Histogram.new("enrich_latency_seconds")
RATE_LIMIT_REMAINING    = Metrics::Gauge.new("rate_limit_remaining")
