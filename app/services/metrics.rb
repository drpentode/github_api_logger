module Metrics
  HISTOGRAM_BUCKETS = [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0].freeze

  class Counter
    def initialize(name)
      @key = "metrics:#{name}"
    end

    def increment(by: 1)
      Sidekiq.redis { |c| c.incrby(@key, by) }
    end

    def value
      Sidekiq.redis { |c| c.get(@key).to_f }
    end
  end

  class Gauge
    def initialize(name)
      @key = "metrics:#{name}"
    end

    def set(value)
      Sidekiq.redis { |c| c.set(@key, value) }
    end

    def value
      Sidekiq.redis { |c| c.get(@key).to_f }
    end
  end

  class Histogram
    def initialize(name)
      @prefix = "metrics:#{name}"
    end

    def observe(value)
      Sidekiq.redis do |c|
        HISTOGRAM_BUCKETS.each { |le| c.incr("#{@prefix}_bucket:#{le}") if value <= le }
        c.incr("#{@prefix}_bucket:+Inf")
        c.incrbyfloat("#{@prefix}_sum", value)
        c.incrby("#{@prefix}_count", 1)
      end
    end

    def read
      Sidekiq.redis do |c|
        buckets = HISTOGRAM_BUCKETS.to_h { |le| [le, c.get("#{@prefix}_bucket:#{le}").to_i] }
        buckets["+Inf"] = c.get("#{@prefix}_bucket:+Inf").to_i
        { buckets: buckets, sum: c.get("#{@prefix}_sum").to_f, count: c.get("#{@prefix}_count").to_i }
      end
    end
  end
end
