class MetricsController < ApplicationController
  CONTENT_TYPE = "text/plain; version=0.0.4; charset=utf-8"

  def show
    response.headers["Content-Type"] = CONTENT_TYPE
    render plain: build_output
  end

  private

  def build_output
    out = []
    counter(out,   "poll_success_total",     "Successful polls",            POLL_SUCCESS_TOTAL)
    counter(out,   "poll_not_modified_total", "304 polls",                   POLL_NOT_MODIFIED_TOTAL)
    gauge(out,     "rate_limit_remaining",    "GitHub rate limit remaining", RATE_LIMIT_REMAINING)
    histogram(out, "enrich_latency_seconds",  "Enrichment latency",          ENRICH_LATENCY)
    out.join("\n") + "\n"
  end

  def counter(out, name, help, metric)
    out << "# HELP #{name} #{help}"
    out << "# TYPE #{name} counter"
    out << "#{name} #{metric.value}"
  end

  def gauge(out, name, help, metric)
    out << "# HELP #{name} #{help}"
    out << "# TYPE #{name} gauge"
    out << "#{name} #{metric.value}"
  end

  def histogram(out, name, help, metric)
    out << "# HELP #{name} #{help}"
    out << "# TYPE #{name} histogram"
    data = metric.read
    Metrics::HISTOGRAM_BUCKETS.each { |le| out << "#{name}_bucket{le=\"#{le}\"} #{data[:buckets][le]}" }
    out << "#{name}_bucket{le=\"+Inf\"} #{data[:buckets]['+Inf']}"
    out << "#{name}_sum #{data[:sum]}"
    out << "#{name}_count #{data[:count]}"
  end
end
