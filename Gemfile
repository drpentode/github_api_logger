source "https://rubygems.org"

ruby "4.0.3"

gem "rails", "~> 8.1.3"
gem "pg", "~> 1.5"
gem "puma", "~> 6.4"
gem "bootsnap", require: false

# HTTP client for GitHub API
gem "faraday", "~> 2.14"
gem "faraday-retry", "~> 2.2"
gem "faraday-net_http", "~> 3.1"

# Background jobs
gem "connection_pool", "~> 2.4"  # sidekiq 7.3 calls pop() positionally; connection_pool 3.x broke that
gem "sidekiq", "~> 7.3"
gem "sidekiq-cron", "~> 1.12"
gem "sidekiq-unique-jobs", "~> 8.0"
gem "redis", "~> 5.2"

# Object storage (S3 API; talks to MinIO in dev)
gem "aws-sdk-s3", "~> 1.150", require: false

# Observability
gem "lograge", "~> 0.14"
gem "prometheus-client", "~> 4.2"

group :development, :test do
  gem "debug", platforms: %i[mri]
  gem "rubocop-rails-omakase", require: false
end

group :test do
  gem "minitest", "~> 5.22"
  gem "factory_bot_rails", "~> 6.4"
  gem "vcr", "~> 6.2"
  gem "webmock", "~> 3.23"
  gem "mocha", "~> 2.4"
end
