# Architecture: Approach 2 — Pipelined Ingestion with Sidekiq

> Build spec for Claude Code. Every section names files, classes, methods, gems, migrations, and tests. Follow Rails 8.1 conventions and the community Ruby style guide (rubocop-rails-omakase, the default in Rails 8). Ruby 4.0.3, Rails 8.1.3, PostgreSQL.

---

## 0. Project Foundation

Build this first. Every later section depends on it.

### 0.1 Initialize the Rails app

Run from an empty repo root:

```bash
rails new . --api --database=postgresql --skip-solid --skip-kamal --skip-test \
  --name=github_ingest
```

Why each flag:

- `--api` produces an API-only app. No views, no asset pipeline, no Propshaft.
- `--database=postgresql` matches the prompt's required system of record.
- `--skip-solid` skips Solid Queue, Solid Cache, and Solid Cable. Approach 2 uses Sidekiq plus Redis, so we do not want competing background-job infrastructure.
- `--skip-kamal` removes Kamal config. Compose handles deployment for the prompt.
- `--skip-test` removes the default test directory. We will re-add Minitest with `factory_bot_rails`, `vcr`, and `webmock` in section 8.

After generation, pin Ruby in `.ruby-version`:

```
4.0.3
```

### 0.2 Gemfile

Replace the generated Gemfile with the following groups. Use exact major versions to keep Bundler resolution deterministic across the reviewer's machine.

```ruby
source "https://rubygems.org"

ruby "4.0.3"

gem "rails", "~> 8.1.3"
gem "pg", "~> 1.5"
gem "puma", "~> 6.4"
gem "bootsnap", require: false

# HTTP client for GitHub API
gem "faraday", "~> 2.9"
gem "faraday-retry", "~> 2.2"
gem "faraday-net_http", "~> 3.1"

# Background jobs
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
```

Run `bundle install` and check `Gemfile.lock` into git.

### 0.3 docker-compose.yml

Six services plus a one-shot `test` service. Place at repo root:

```yaml
services:
  db:
    image: postgres:16
    environment:
      POSTGRES_USER: github_ingest
      POSTGRES_PASSWORD: github_ingest
      POSTGRES_DB: github_ingest_development
    ports: ["5432:5432"]
    volumes: ["pgdata:/var/lib/postgresql/data"]
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U github_ingest"]
      interval: 5s
      timeout: 5s
      retries: 10

  redis:
    image: redis:7-alpine
    ports: ["6379:6379"]
    healthcheck: { test: ["CMD", "redis-cli", "ping"], interval: 5s }

  minio:
    image: minio/minio:latest
    command: server /data --console-address ":9001"
    environment:
      MINIO_ROOT_USER: minioadmin
      MINIO_ROOT_PASSWORD: minioadmin
    ports: ["9000:9000", "9001:9001"]
    volumes: ["miniodata:/data"]

  minio-init:
    image: minio/mc:latest
    depends_on: [minio]
    entrypoint: >
      /bin/sh -c "
        mc alias set local http://minio:9000 minioadmin minioadmin &&
        mc mb -p local/avatars || true &&
        mc anonymous set download local/avatars
      "

  web:
    build: .
    command: bin/rails server -b 0.0.0.0 -p 3000
    environment: &app_env
      DATABASE_URL: postgres://github_ingest:github_ingest@db:5432/github_ingest_development
      REDIS_URL: redis://redis:6379/0
      S3_ENDPOINT: http://minio:9000
      S3_REGION: us-east-1
      S3_ACCESS_KEY_ID: minioadmin
      S3_SECRET_ACCESS_KEY: minioadmin
      S3_BUCKET: avatars
      RAILS_LOG_TO_STDOUT: "1"
    depends_on:
      db: { condition: service_healthy }
      redis: { condition: service_healthy }
    ports: ["3000:3000"]

  worker:
    build: .
    command: bundle exec sidekiq -C config/sidekiq.yml
    environment: *app_env
    depends_on: [db, redis]

  cron:
    build: .
    command: bundle exec sidekiq -C config/sidekiq.yml -q ingest -c 1
    environment:
      <<: *app_env
      SIDEKIQ_CRON_ENABLED: "1"
    depends_on: [db, redis]

  test:
    build: .
    command: bin/rails db:test:prepare test
    environment:
      <<: *app_env
      DATABASE_URL: postgres://github_ingest:github_ingest@db:5432/github_ingest_test
      RAILS_ENV: test
    depends_on:
      db: { condition: service_healthy }
      redis: { condition: service_healthy }
    profiles: ["test"]

volumes:
  pgdata:
  miniodata:
```

Reviewer commands required by the prompt:

- `docker compose up --build` boots web, worker, cron, db, redis, minio.
- `docker compose run --rm web bin/rails db:prepare` initializes the schema on first boot.
- `docker compose run --rm test` runs the suite.

### 0.4 Dockerfile

Use Rails 8's generated multi-stage Dockerfile as a starting point. Edit the runtime stage to install `libpq-dev`, `tzdata`, and `libvips` (for ActiveStorage variants if needed). Do not bake credentials. Use `bundle config set --local without 'development'` only in production builds.

### 0.5 Environment variables

Maintain `.env.example` at the repo root listing every variable referenced in `docker-compose.yml`. Add a one-line README pointer in section 9.

### 0.6 Application configuration

Edit `config/application.rb`:

```ruby
config.active_job.queue_adapter = :sidekiq
config.time_zone = "UTC"
config.eager_load_paths << Rails.root.join("app/services")
```

Rails 8.1 autoloads `app/services` if it exists, but `eager_load_paths` is explicit and safer.

Add `config/initializers/sidekiq.rb`:

```ruby
Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL") }
  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end
  config.server_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Server
  end
  SidekiqUniqueJobs::Server.configure(config)

  if ENV["SIDEKIQ_CRON_ENABLED"] == "1"
    schedule_file = Rails.root.join("config/schedule.yml")
    Sidekiq::Cron::Job.load_from_hash(YAML.load_file(schedule_file))
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL") }
  config.client_middleware do |chain|
    chain.add SidekiqUniqueJobs::Middleware::Client
  end
end
```

Add `config/sidekiq.yml`:

```yaml
:concurrency: 5
:queues:
  - [ingest, 1]
  - [enrich, 5]
  - [avatars, 2]
:timeout: 25
```

Add `config/schedule.yml`:

```yaml
ingest_poll:
  cron: "* * * * *"            # every minute
  class: "Ingestion::PollJob"
  queue: "ingest"
```

### 0.7 Linting and CI

Generate `.rubocop.yml` from `rubocop-rails-omakase` (Rails 8.1 default):

```yaml
inherit_gem:
  rubocop-rails-omakase: rubocop.yml
```

Run `bin/rubocop -a` after each major change.

---

## 1. User Story 1: Ingest GitHub Push Events

> Acceptance: events ingested from `https://api.github.com/events`, only `PushEvent` items processed, each event persisted durably, identifiable later, ingestion is repeatable or continuous.

### 1.1 GitHub client

Path: `app/services/github/client.rb`

A thin Faraday wrapper. Middlewares (defined in section 5) handle ETag caching, rate-limit accounting, and the token bucket. The client itself only knows how to issue HTTP calls and surface a typed response.

```ruby
module Github
  class Client
    BASE_URL = "https://api.github.com"
    USER_AGENT = "strongmind-ingest/1.0 (+contact: ops@example.com)"

    Response = Data.define(:status, :headers, :body, :etag, :rate_remaining, :rate_reset_at)

    def initialize(connection: build_connection)
      @connection = connection
    end

    def get(path, headers: {})
      response = @connection.get(path) do |req|
        headers.each { |k, v| req.headers[k] = v }
      end
      Response.new(
        status: response.status,
        headers: response.headers,
        body: response.body,
        etag: response.headers["etag"],
        rate_remaining: response.headers["x-ratelimit-remaining"]&.to_i,
        rate_reset_at: response.headers["x-ratelimit-reset"]&.to_i&.then { |t| Time.at(t) }
      )
    end

    def events(etag: nil)
      headers = etag ? { "If-None-Match" => etag } : {}
      get("/events", headers: headers)
    end

    def fetch(absolute_url)
      get(absolute_url.delete_prefix(BASE_URL))
    end

    private

    def build_connection
      Faraday.new(url: BASE_URL, headers: { "User-Agent" => USER_AGENT, "Accept" => "application/vnd.github+json" }) do |f|
        f.use Github::Middleware::ConditionalGet
        f.use Github::Middleware::RateLimitState
        f.use Github::Middleware::TokenBucket
        f.request :retry, max: 2, interval: 0.5, backoff_factor: 2,
          retry_statuses: [502, 503, 504], methods: %i[get]
        f.response :json, content_type: /\bjson$/
        f.adapter :net_http
      end
    end
  end
end
```

### 1.2 PollState model

A singleton row that tracks poll progress so restarts resume cleanly.

Migration `db/migrate/<ts>_create_poll_states.rb`:

```ruby
class CreatePollStates < ActiveRecord::Migration[8.1]
  def change
    create_table :poll_states do |t|
      t.string   :name, null: false
      t.string   :last_etag
      t.string   :last_seen_event_id
      t.integer  :rate_remaining
      t.datetime :rate_reset_at
      t.datetime :last_polled_at
      t.timestamps
    end
    add_index :poll_states, :name, unique: true
  end
end
```

Model `app/models/poll_state.rb`:

```ruby
class PollState < ApplicationRecord
  GLOBAL = "global"

  def self.global
    find_or_create_by!(name: GLOBAL)
  end

  # Called when /events returned a 200 with new content. The caller passes
  # the highest-seen event id so this column has exactly one source of truth.
  def record_success!(etag:, last_event_id:, rate_remaining:, rate_reset_at:)
    update!(
      last_etag:          etag,
      last_seen_event_id: last_event_id,
      rate_remaining:     rate_remaining,
      rate_reset_at:      rate_reset_at,
      last_polled_at:     Time.current
    )
  end

  # Called when /events returned a 304. Nothing new was observed, so leave
  # last_etag and last_seen_event_id alone and only refresh telemetry.
  def record_not_modified!(rate_remaining:, rate_reset_at:)
    update!(
      rate_remaining:  rate_remaining,
      rate_reset_at:   rate_reset_at,
      last_polled_at:  Time.current
    )
  end
end
```

Two methods rather than one with a `nil`-as-sentinel parameter. Each call site states its intent at the point of use, and `last_seen_event_id` has a single writer.

### 1.3 Singleton lock

Path: `app/services/ingestion/lock.rb`

Wraps `SET key NX EX 90` so the cron service and a manually-invoked poll cannot run concurrently.

```ruby
module Ingestion
  class Lock
    KEY = "ingest:lock"
    TTL_SECONDS = 90

    def self.with(redis: Sidekiq.redis_pool, &block)
      acquired = redis.with { |c| c.set(KEY, Process.pid, nx: true, ex: TTL_SECONDS) }
      return :skipped unless acquired

      begin
        block.call
      ensure
        redis.with { |c| c.del(KEY) }
      end
    end
  end
end
```

### 1.4 PollJob

Path: `app/jobs/ingestion/poll_job.rb`

```ruby
module Ingestion
  class PollJob < ApplicationJob
    queue_as :ingest

    def perform
      Ingestion::Lock.with do
        state    = PollState.global
        client   = Github::Client.new
        response = client.events(etag: state.last_etag)

        case response.status
        when 304
          Rails.logger.info(event: "poll", outcome: "not_modified")
          state.record_not_modified!(
            rate_remaining: response.rate_remaining,
            rate_reset_at:  response.rate_reset_at
          )
        when 200
          last_event_id = process_page(response.body)
          state.record_success!(
            etag:           response.etag,
            last_event_id:  last_event_id,
            rate_remaining: response.rate_remaining,
            rate_reset_at:  response.rate_reset_at
          )
        else
          Rails.logger.warn(event: "poll", outcome: "unexpected_status", status: response.status)
        end
      end
    end

    private

    # Returns the id of the newest event on the page so the caller can persist it.
    # Has no side effects on PollState; that is the perform method's job.
    def process_page(events)
      pushes = events.select { |e| e["type"] == "PushEvent" }
      Rails.logger.info(event: "poll", outcome: "ok", events_seen: events.size, pushes: pushes.size)

      pushes.each { |event| Ingestion::Runner.persist(event) }

      events.first&.dig("id")
    end
  end
end
```

`process_page` is now a pure-ish function that returns the highest-seen id rather than mutating the in-memory `state`. The 304 and 200 branches each call the `PollState` method that matches their intent, with no sentinel arguments.

### 1.5 Runner (persist + enqueue enrichment)

Path: `app/services/ingestion/runner.rb`

```ruby
module Ingestion
  module Runner
    module_function

    def persist(event)
      ActiveRecord::Base.transaction do
        raw = RawEvent.upsert_all(
          [{
            github_event_id: event["id"],
            event_type: event["type"],
            payload: event,
            etag: event["etag"],
            fetched_at: Time.current
          }],
          unique_by: :github_event_id,
          returning: %w[id]
        ).rows.flatten.first

        push_attrs = PayloadProjector.project(event).merge(raw_event_id: raw)
        PushEvent.upsert_all([push_attrs], unique_by: :github_event_id)
      end

      Enrichment::ActorJob.perform_async(event.dig("actor", "id"))
      Enrichment::RepoJob.perform_async(event.dig("repo", "id"))
    rescue => e
      Rails.logger.error(event: "persist", error: e.class.name, message: e.message, github_event_id: event["id"])
      raise
    end
  end
end
```

### 1.6 Tests

- Unit: `test/services/github/client_test.rb` covers 200 and 304 handling with VCR.
- Job: `test/jobs/ingestion/poll_job_test.rb` runs the job inline against a fixture page and asserts row counts and that running it twice produces zero new rows.
- Lock: `test/services/ingestion/lock_test.rb` proves a second concurrent caller receives `:skipped`.

---

## 2. User Story 2: Persist Raw and Structured Data

> Acceptance: raw payloads retained, structured fields queryable without JSON parsing, repository identifier, push identifier, ref, head, before are first-class columns.

### 2.1 RawEvent model

Migration:

```ruby
class CreateRawEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :raw_events do |t|
      t.string   :github_event_id, null: false
      t.string   :event_type, null: false
      t.jsonb    :payload, null: false
      t.string   :etag
      t.datetime :fetched_at, null: false
      t.timestamps
    end
    add_index :raw_events, :github_event_id, unique: true
    add_index :raw_events, :event_type
    add_index :raw_events, :fetched_at
  end
end
```

Model `app/models/raw_event.rb`:

```ruby
class RawEvent < ApplicationRecord
  has_one :push_event, dependent: :restrict_with_exception
  validates :github_event_id, :event_type, :payload, :fetched_at, presence: true
end
```

### 2.2 PushEvent model

Migration:

```ruby
class CreatePushEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :push_events do |t|
      t.references :raw_event, null: false, foreign_key: true
      t.string  :github_event_id, null: false
      t.bigint  :repo_github_id, null: false
      t.bigint  :push_id,        null: false
      t.string  :ref,            null: false
      t.string  :head_sha,       null: false
      t.string  :before_sha,     null: false
      t.bigint  :actor_github_id
      t.datetime :occurred_at,   null: false
      t.timestamps
    end
    add_index :push_events, :github_event_id, unique: true
    add_index :push_events, :repo_github_id
    add_index :push_events, :actor_github_id
    add_index :push_events, :occurred_at
  end
end
```

Model `app/models/push_event.rb`:

```ruby
class PushEvent < ApplicationRecord
  belongs_to :raw_event
  belongs_to :actor,      foreign_key: :actor_github_id, primary_key: :github_id, optional: true
  belongs_to :repository, foreign_key: :repo_github_id,  primary_key: :github_id, optional: true

  validates :github_event_id, :repo_github_id, :push_id, :ref, :head_sha, :before_sha, :occurred_at, presence: true

  scope :recent, ->(limit = 100) { order(occurred_at: :desc).limit(limit) }
end
```

### 2.3 Payload projector

Path: `app/services/payload_projector.rb`

A pure function. No DB, no HTTP. Easy to unit test snapshot-style.

```ruby
module PayloadProjector
  module_function

  def project(event)
    payload = event.fetch("payload")
    {
      github_event_id:  event.fetch("id"),
      repo_github_id:   event.dig("repo", "id"),
      push_id:          payload.fetch("push_id"),
      ref:              payload.fetch("ref"),
      head_sha:         payload.fetch("head"),
      before_sha:       payload.fetch("before"),
      actor_github_id:  event.dig("actor", "id"),
      occurred_at:      Time.iso8601(event.fetch("created_at"))
    }
  end
end
```

### 2.4 Read API

Path: `app/controllers/events_controller.rb`

```ruby
class EventsController < ApplicationController
  def index
    events = PushEvent.recent(params.fetch(:limit, 100).to_i)
    render json: events.as_json(only: %i[github_event_id repo_github_id push_id ref head_sha before_sha occurred_at])
  end

  def show
    event = PushEvent.find_by!(github_event_id: params[:id])
    render json: {
      structured: event.as_json,
      raw: event.raw_event.payload
    }
  end
end
```

Route in `config/routes.rb`:

```ruby
resources :events, only: %i[index show], param: :id, constraints: { id: /[^\/]+/ }
```

### 2.5 Tests

- `test/services/payload_projector_test.rb` runs golden-fixture cases.
- `test/controllers/events_controller_test.rb` covers `GET /events` and `GET /events/:id`.

---

## 3. User Story 3: Enrich Push Events

> Acceptance: actor and repository data fetched via the URLs in the payload, persisted durably, no obvious repeated fetches, approach explained.

### 3.1 Actor model

Migration:

```ruby
class CreateActors < ActiveRecord::Migration[8.1]
  def change
    create_table :actors do |t|
      t.bigint   :github_id, null: false
      t.string   :login
      t.string   :display_login
      t.string   :avatar_url
      t.datetime :last_enriched_at
      t.timestamps
    end
    add_index :actors, :github_id, unique: true
  end
end
```

Model `app/models/actor.rb`:

```ruby
class Actor < ApplicationRecord
  has_one_attached :avatar

  ENRICHMENT_TTL = 24.hours

  def stale?(now: Time.current)
    last_enriched_at.nil? || last_enriched_at < now - ENRICHMENT_TTL
  end
end
```

### 3.2 Repository model

Migration mirrors `actors`, with columns `github_id`, `name`, `full_name`, `url`, `last_payload jsonb`, `last_enriched_at`. Same `stale?` predicate.

### 3.3 Enrichment jobs

Path: `app/jobs/enrichment/actor_job.rb`

```ruby
module Enrichment
  class ActorJob < ApplicationJob
    queue_as :enrich

    sidekiq_options lock: :until_executed,
                    on_conflict: :reject,
                    lock_args_method: ->(args) { [args.first] },
                    lock_ttl: 1.hour.to_i

    def perform(github_id)
      actor = Actor.find_or_initialize_by(github_id: github_id)
      return if actor.persisted? && !actor.stale?

      response = Github::Client.new.fetch("https://api.github.com/users/#{login_for(github_id)}")
      return unless response.status == 200

      actor.update!(
        login: response.body["login"],
        display_login: response.body["name"],
        avatar_url: response.body["avatar_url"],
        last_enriched_at: Time.current
      )

      MirrorAvatarJob.perform_async(actor.id) if actor.avatar_url.present?
    end

    private

    def login_for(github_id)
      # PushEvent payload carries actor.login. Fall back to /user/:id if needed.
      PushEvent.where(actor_github_id: github_id).pick(Arel.sql("payload_actor_login")) ||
        github_id.to_s
    end
  end
end
```

`Enrichment::RepoJob` follows the same shape. Its `lock_args_method` keys off the repo github id.

### 3.4 Tests

- `test/jobs/enrichment/actor_job_test.rb` proves: first run hits the API, second run within TTL is a no-op, third run after the TTL re-fetches.
- VCR cassettes for `users/:login` and `repos/:owner/:repo`.

---

## 4. User Story 4: Operability and Observability

> Acceptance: logs show ingestion behavior, success, failures, retries; malformed input handled gracefully; no crash-loop on transient failures.

### 4.1 Lograge

Path: `config/initializers/lograge.rb`

```ruby
Rails.application.configure do
  config.lograge.enabled = true
  config.lograge.formatter = Lograge::Formatters::Json.new
  config.lograge.custom_options = lambda do |event|
    { request_id: event.payload[:request_id], correlation_id: Thread.current[:correlation_id] }
  end
end
```

In `Ingestion::PollJob#perform`, wrap the body in `Thread.current[:correlation_id] = SecureRandom.uuid` so every log line in a poll cycle ties together. Use the structured-hash logger style (`Rails.logger.info(event: "poll", outcome: ...)`) consistently.

### 4.2 Prometheus metrics

Path: `app/controllers/metrics_controller.rb`

```ruby
class MetricsController < ApplicationController
  def show
    response.headers["Content-Type"] = Prometheus::Client::Formats::Text::CONTENT_TYPE
    render plain: Prometheus::Client::Formats::Text.marshal(Prometheus::Client.registry)
  end
end
```

Path: `config/initializers/prometheus.rb` declares counters and histograms:

```ruby
PROMETHEUS = Prometheus::Client.registry

POLL_SUCCESS_TOTAL    = PROMETHEUS.counter(:poll_success_total, docstring: "Successful polls")
POLL_NOT_MODIFIED_TOTAL = PROMETHEUS.counter(:poll_not_modified_total, docstring: "304 polls")
ENRICH_LATENCY = PROMETHEUS.histogram(:enrich_latency_seconds, docstring: "Enrichment latency")
RATE_LIMIT_REMAINING  = PROMETHEUS.gauge(:rate_limit_remaining, docstring: "GitHub rate limit remaining")
```

Increment counters in `PollJob` and the enrichment jobs.

### 4.3 Healthcheck

Path: `app/controllers/healthz_controller.rb`

```ruby
class HealthzController < ApplicationController
  def show
    state = PollState.global
    fresh = state.last_polled_at && state.last_polled_at > 5.minutes.ago
    status = fresh ? :ok : :service_unavailable
    render json: { last_polled_at: state.last_polled_at, fresh: fresh }, status: status
  end
end
```

Routes:

```ruby
get "/healthz", to: "healthz#show"
get "/metrics", to: "metrics#show"
```

### 4.4 Sidekiq Web UI

In `config/routes.rb`, behind basic auth:

```ruby
require "sidekiq/web"

Sidekiq::Web.use(Rack::Auth::Basic) do |user, pass|
  ActiveSupport::SecurityUtils.secure_compare(user, ENV.fetch("SIDEKIQ_USER", "admin")) &
    ActiveSupport::SecurityUtils.secure_compare(pass, ENV.fetch("SIDEKIQ_PASSWORD", "admin"))
end

mount Sidekiq::Web => "/sidekiq"
```

### 4.5 Error handling and crash-loop prevention

In `ApplicationJob`:

```ruby
class ApplicationJob < ActiveJob::Base
  retry_on Faraday::TimeoutError, wait: :polynomially_longer, attempts: 5
  retry_on Faraday::ConnectionFailed, wait: :polynomially_longer, attempts: 5
  discard_on ActiveJob::DeserializationError
end
```

For malformed payloads, `PayloadProjector` raises `KeyError`. Catch it in `Ingestion::Runner.persist`, log at `error` level with the offending `github_event_id`, and store the raw row anyway so the audit trail is intact.

---

## 5. Extension A: Rate Limiting and Fan-Out Control

### 5.1 ConditionalGet middleware

Path: `app/services/github/middleware/conditional_get.rb`

This middleware is a no-op on outbound. The PollJob already passes `If-None-Match`. The middleware exists to log a counter metric and pass through. Keeping it as a separate class keeps the middleware stack composable for future per-resource ETag caching.

### 5.2 RateLimitState middleware

Path: `app/services/github/middleware/rate_limit_state.rb`

```ruby
module Github
  module Middleware
    class RateLimitState < Faraday::Middleware
      KEY = "github:rate_limit"

      def on_complete(env)
        remaining = env.response_headers["x-ratelimit-remaining"]&.to_i
        reset_at  = env.response_headers["x-ratelimit-reset"]&.to_i
        return unless remaining && reset_at

        Sidekiq.redis { |c| c.hset(KEY, "remaining", remaining, "reset_at", reset_at) }
        RATE_LIMIT_REMAINING.set(remaining)
      end
    end
  end
end
```

### 5.3 TokenBucket middleware

Path: `app/services/github/middleware/token_bucket.rb`

Before each call, read `github:rate_limit` from Redis. If `remaining` is zero and `reset_at` is in the future, raise `Github::RateLimitExceeded`. The job retries by re-enqueuing itself after `reset_at`.

```ruby
module Github
  class RateLimitExceeded < StandardError
    attr_reader :retry_at
    def initialize(retry_at:)
      @retry_at = retry_at
      super("rate limit exceeded; retry at #{retry_at.iso8601}")
    end
  end

  module Middleware
    class TokenBucket < Faraday::Middleware
      def call(env)
        state = Sidekiq.redis { |c| c.hgetall("github:rate_limit") }
        if state["remaining"].to_i.zero? && state["reset_at"].to_i > Time.now.to_i
          raise Github::RateLimitExceeded.new(retry_at: Time.at(state["reset_at"].to_i))
        end
        @app.call(env)
      end
    end
  end
end
```

### 5.4 Reschedule on 429 / 403

In `ApplicationJob`:

```ruby
rescue_from Github::RateLimitExceeded do |error|
  retry_job(wait: error.retry_at - Time.current + rand(5..15))
end
```

`retry_job` schedules the same job at `reset_at` plus jitter without consuming a Sidekiq retry slot.

### 5.5 Tests

- `test/services/github/middleware/token_bucket_test.rb` raises when Redis state shows zero remaining.
- `test/jobs/ingestion/poll_job_test.rb` reschedules on `RateLimitExceeded`.

---

## 6. Extension B: Idempotency and Restart Safety

### 6.1 Database constraints

`UNIQUE(github_event_id)` is in place on both `raw_events` and `push_events`. Use `upsert_all(..., unique_by: :github_event_id)` so duplicates are silently dropped at the database layer.

### 6.2 Idempotent upserts

`actors` and `repositories` use the same pattern keyed on `github_id`. Avoid `find_or_create_by` because it races; prefer `Model.upsert_all([...], unique_by: :github_id, returning: %w[id])` and then reload by id.

### 6.3 Restart resume

The `poll_state` row stores `last_etag`. On restart, the next `Ingestion::PollJob` reads it and sends `If-None-Match`. If the page has changed, idempotent inserts handle the overlap. No cursor logic needed.

### 6.4 Lock auto-release

`Ingestion::Lock::TTL_SECONDS = 90` means a worker that crashes between `SET` and the cleanup `DEL` releases the lock within ninety seconds. Adjust if the poll cycle plus job latency ever exceeds that.

### 6.5 Tests

`test/integration/idempotency_test.rb` runs `Ingestion::Runner.persist` twice over the same fixture and asserts the row counts are unchanged on the second pass.

---

## 7. Extension C: Object Storage

### 7.1 ActiveStorage configuration

`config/storage.yml`:

```yaml
amazon:
  service: S3
  endpoint: <%= ENV.fetch("S3_ENDPOINT") %>
  access_key_id: <%= ENV.fetch("S3_ACCESS_KEY_ID") %>
  secret_access_key: <%= ENV.fetch("S3_SECRET_ACCESS_KEY") %>
  region: <%= ENV.fetch("S3_REGION") %>
  bucket: <%= ENV.fetch("S3_BUCKET") %>
  force_path_style: true
```

`config/environments/development.rb` and `production.rb`:

```ruby
config.active_storage.service = :amazon
```

### 7.2 MirrorAvatarJob

Path: `app/jobs/mirror_avatar_job.rb`

```ruby
class MirrorAvatarJob < ApplicationJob
  queue_as :avatars

  sidekiq_options lock: :until_executed, lock_ttl: 1.hour.to_i

  def perform(actor_id)
    actor = Actor.find(actor_id)
    return if actor.avatar.attached? && !avatar_changed?(actor)

    response = Faraday.get(actor.avatar_url)
    return unless response.success?

    actor.avatar.attach(
      io: StringIO.new(response.body),
      filename: "#{actor.github_id}.png",
      content_type: response.headers["content-type"] || "image/png",
      identify: false
    )
  end

  private

  def avatar_changed?(actor)
    Faraday.head(actor.avatar_url).headers["etag"] != actor.avatar.blob.metadata["upstream_etag"]
  end
end
```

### 7.3 Storage::PurgeJob

Path: `app/jobs/storage/purge_job.rb`

A daily sweep that detaches avatars whose actor has not appeared in a push in the last 30 days. Schedule it via `config/schedule.yml`.

```ruby
module Storage
  class PurgeJob < ApplicationJob
    queue_as :avatars

    def perform
      cutoff = 30.days.ago
      stale_actor_ids = Actor.where(<<~SQL).pluck(:id)
        last_enriched_at < '#{cutoff.iso8601}'
        AND id NOT IN (
          SELECT actor_github_id FROM push_events WHERE occurred_at > '#{cutoff.iso8601}'
        )
      SQL
      Actor.where(id: stale_actor_ids).find_each { |a| a.avatar.purge_later }
    end
  end
end
```

Add to `config/schedule.yml`:

```yaml
storage_purge:
  cron: "0 4 * * *"
  class: "Storage::PurgeJob"
  queue: "avatars"
```

### 7.4 Tests

- `test/jobs/mirror_avatar_job_test.rb` proves: first call attaches, second call within freshness skips, third call with a changed upstream ETag re-attaches.
- `test/jobs/storage/purge_job_test.rb` proves stale avatars are detached.

---

## 8. Extension D: Testing Strategy

### 8.1 Framework

Minitest. Re-add the `test/` directory and a `test/test_helper.rb`:

```ruby
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "vcr"
require "webmock/minitest"
require "factory_bot_rails"
require "sidekiq/testing"

Sidekiq::Testing.fake!

VCR.configure do |c|
  c.cassette_library_dir = "test/cassettes"
  c.hook_into :webmock
  c.default_cassette_options = { record: :once }
end

class ActiveSupport::TestCase
  include FactoryBot::Syntax::Methods
  parallelize(workers: :number_of_processors)
end
```

### 8.2 Test layers

- **Unit** (`test/services/`, `test/models/`): `PayloadProjector`, middlewares, `PollState`, `Actor#stale?`. No DB hits except where unavoidable.
- **Job** (`test/jobs/`): each job in isolation with stubbed HTTP via VCR and a real DB.
- **Integration** (`test/integration/`): one end-to-end test runs `Ingestion::PollJob#perform` against a recorded `/events` page and asserts: N raw rows, N push rows, M enrichment jobs enqueued, second run inserts zero new rows, `poll_state` advanced.
- **Lock test**: spawns two threads contesting `Ingestion::Lock.with`, asserts only one runs the block.

### 8.3 Compose test service

Already defined in section 0.3 under the `test` profile. Reviewer command:

```bash
docker compose run --rm test
```

### 8.4 Fixtures

Check in two cassettes under `test/cassettes/`:

- `events_page_200.yml`: a real `/events` response captured once.
- `events_page_304.yml`: a follow-up call with `If-None-Match` returning 304.

Plus a JSON fixture at `test/fixtures/files/push_event.json` for the projector unit test.

---

## 9. README and Verification

`README.md` must include:

1. **How to start the system**: `docker compose up --build`
2. **How to run ingestion**: ingestion runs automatically via the `cron` service every minute. To trigger manually: `docker compose exec web bin/rails runner "Ingestion::PollJob.perform_now"`
3. **How to run tests**: `docker compose run --rm test`
4. **How to verify it's working**:
   - `docker compose logs -f web cron worker` should show structured JSON lines with `event: "poll"` once per minute.
   - After 60 seconds, `docker compose exec db psql -U github_ingest github_ingest_development -c "SELECT count(*) FROM push_events;"` returns a positive count.
   - `curl http://localhost:3000/healthz` returns `{"fresh": true}`.
   - `curl http://localhost:3000/metrics | grep poll_success_total` shows a non-zero counter.
   - `curl http://localhost:3000/events | jq '.[0]'` returns a structured push event.
   - The Sidekiq UI at `http://localhost:3000/sidekiq` shows the `ingest`, `enrich`, and `avatars` queues.
5. **Expected timing**: first events should appear within sixty seconds of `docker compose up`.

---

## 10. Build order for Claude Code

Implement strictly in this order. Each step boots and tests cleanly before moving on.

1. Section 0 (foundation), then `bin/rails db:prepare`, confirm `bin/rails server` starts.
2. Section 2.1 and 2.2 migrations, then 2.3 projector with unit tests.
3. Section 1.1 client and middlewares (sections 5.1 to 5.3), with VCR-backed unit tests.
4. Section 1.2 to 1.5 PollJob and Runner, integration test with fixture page.
5. Section 3 enrichment models and jobs.
6. Section 7 ActiveStorage and MirrorAvatarJob.
7. Section 4 observability surfaces.
8. Section 5.4 retry policy and section 6 idempotency tests.
9. Section 7.3 PurgeJob.
10. Section 8 final test pass and section 9 README.

Stop after each step, run `docker compose run --rm test`, and only proceed when green.
