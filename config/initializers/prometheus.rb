require "prometheus/client/formats/text"

PROMETHEUS = Prometheus::Client.registry

POLL_SUCCESS_TOTAL     = PROMETHEUS.counter(:poll_success_total,     docstring: "Successful polls")
POLL_NOT_MODIFIED_TOTAL = PROMETHEUS.counter(:poll_not_modified_total, docstring: "304 polls")
ENRICH_LATENCY         = PROMETHEUS.histogram(:enrich_latency_seconds, docstring: "Enrichment latency")
RATE_LIMIT_REMAINING   = PROMETHEUS.gauge(:rate_limit_remaining,     docstring: "GitHub rate limit remaining")
