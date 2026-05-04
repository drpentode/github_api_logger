class ApplicationJob < ActiveJob::Base
  retry_on Faraday::TimeoutError,        wait: :polynomially_longer, attempts: 5
  retry_on Faraday::ConnectionFailed,    wait: :polynomially_longer, attempts: 5
  discard_on ActiveJob::DeserializationError

  rescue_from Github::RateLimitExceeded do |error|
    retry_job(wait: error.retry_at - Time.current + rand(5..15))
  end
end
