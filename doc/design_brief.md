# Design Brief: GitHub Ingest Service

## Data Modeling

### Overview

The schema uses a two-layer approach: one table for raw storage and one for structured extraction. This cleanly separates durability concerns from query concerns and lets each table evolve independently.

### `poll_states`

A single row (keyed on `name = "global"`) that survives restarts. It stores the last ETag so the next poll can send `If-None-Match` and receive a 304 when nothing has changed, preserving rate limit budget. It also tracks `last_polled_at` for health monitoring and `rate_remaining`/`rate_reset_at` for observability.

Using a database row rather than Redis for poll state means the state survives a Redis flush and is inspectable without a Redis client.

### `raw_events`

Every inbound GitHub event is written here verbatim as a JSONB `payload` column before any projection or filtering occurs. This provides an audit trail and a recovery path: if the projection logic changes, historical data can be re-projected without re-fetching from the API.

`github_event_id` carries a unique index, so duplicate ingestion attempts — from a restart, a manual re-run, or a race between the cron job and a manual trigger — are silently collapsed at the database layer via `upsert_all`.

Only `PushEvent` rows are projected downstream, but all event types are stored, which leaves the door open for future analysis of other event types without historical backfill.

### `push_events`

Structured columns extracted from the raw payload by `PayloadProjector`. Every field required by Story 2 (`repo_github_id`, `push_id`, `ref`, `head_sha`, `before_sha`) is a typed first-class column, queryable and indexable without JSON operators.

The table references `raw_events` via a foreign key, so the full payload is always one join away. `github_event_id` is duplicated here (not just inherited from the FK) to allow direct lookup by event identifier without joining, and to carry its own unique constraint for idempotent upserts independent of the raw table.

`actor_github_id` and `repo_github_id` are stored as bare integers now and will become foreign keys once the `actors` and `repositories` enrichment tables are added in Story 3.

### `actors` and `repositories` (Story 3)

These tables will be populated asynchronously by enrichment jobs. Each carries a `last_enriched_at` timestamp and a 24-hour staleness TTL to bound re-fetch frequency. Using separate tables (rather than embedding actor/repo data directly in `push_events`) avoids redundant storage when the same actor or repo appears across many events.

## Enrichment Strategy (Story 3)

### How enrichment works

Each ingested `PushEvent` triggers two background jobs — `Enrichment::ActorJob` and `Enrichment::RepoJob` — enqueued via Sidekiq on the `enrich` queue. The jobs run asynchronously so ingestion latency is unaffected.

Both jobs follow the same pattern:

1. Look up or initialize the record by `github_id`.
2. Return immediately if the record exists and was enriched within the last 24 hours (`last_enriched_at` TTL check).
3. Derive the API URL from the raw event payload — the actor URL is constructed from the actor login found in the JSONB payload, and the repository URL is read directly from `payload->'repo'->>'url'`.
4. Fetch from the GitHub API and persist the response.

### Why asynchronous

Enrichment makes additional API calls per event. Running synchronously inside the poll job would multiply API calls by the number of push events per page (up to 30), burning through the 60 requests/hour unauthenticated limit almost immediately. Decoupling to background jobs lets the ingest pipeline remain fast and lets enrichment pace itself.

### Avoiding unnecessary fetches

Three layers prevent redundant API calls:

- **TTL check**: if `last_enriched_at` is within 24 hours, the job returns early with no HTTP request.
- **`sidekiq-unique-jobs`**: if multiple events reference the same actor or repository, only one enrichment job runs per unique `github_id` at a time (`lock: :until_executed`). Duplicates are rejected rather than queued.
- **ETag on the poll itself**: the `If-None-Match` header means the `/events` endpoint returns 304 when nothing has changed, preventing any downstream enrichment jobs from being enqueued at all.

### Tradeoffs

- Actor data is fetched by login (derived from the raw payload), not numeric ID. GitHub's unauthenticated API does not support lookup by numeric ID, so the login is the only durable key available.
- Enrichment data is eventually consistent. Between the time an event is ingested and the time the enrichment job runs, `push_events.actor_github_id` has no corresponding `actors` row. This is acceptable for analysis workloads.
- The 24-hour TTL is a fixed constant. A more sophisticated system might vary TTL by account activity, but the fixed value is simple and sufficient for the stated goal.

### What was not modeled

- No soft-delete or archival columns. Events are append-only; nothing is ever updated in `raw_events` or `push_events` after initial write.
- No multi-tenancy. A single `poll_states` row is sufficient for polling a single unauthenticated stream.
- No pagination cursor on `push_events`. The `recent` scope returns the newest N rows; cursor-based pagination is deferred until a concrete query volume justifies it.

---

## Idempotency & Restart Safety

### Duplicate event handling

The natural idempotency key for this domain is `github_event_id`. All ingest writes use `upsert_all` with `unique_by: :github_event_id` rather than insert-ignore (`ON CONFLICT DO NOTHING`) so that a re-ingested event overwrites stale data rather than silently discarding it. The unique index enforces this at the database layer regardless of application-level checks.

Actor and repository enrichment use the same pattern keyed on `github_id`. `upsert_all` is preferred over `find_or_create_by` + `update!` because the latter has a window where two concurrent workers can both read "not found", both attempt an insert, and one fails with a unique constraint violation. With `upsert_all`, both workers succeed — the second write overwrites the first with equivalent data and no exception is raised.

**Tradeoff**: upsert-on-conflict updates `updated_at` and overwrites every enrichment field on every re-ingest. An alternative is insert-ignore (skip if already exists), which avoids the write amplification but means a partially-written row from a crashed job will never be corrected. Upsert is the safer default; insert-ignore would be appropriate if writes were provably idempotent field-by-field (e.g., immutable events).

### Restart safety and resume

Poll state (ETag, `last_polled_at`, rate limit counters) is stored in PostgreSQL rather than Redis. This means state survives a Redis flush and is inspectable without a Redis client. On restart, `PollJob` reads `last_etag` and sends `If-None-Match`. If the page has not changed, the server returns 304 and no work is done. If it has changed, the new events are ingested and `upsert_all` handles any overlap with rows already written in the previous run.

**Tradeoff**: ETag-based resumption is coarser than a position-based cursor (e.g., storing the last-seen event ID and skipping already-ingested IDs). If the GitHub CDN discards the ETag — on a cache purge or server restart — the next poll receives a full 200 and re-processes the entire page. `upsert_all` makes this safe (no duplicate rows), but enrichment jobs are re-enqueued for every event on the page, producing redundant but harmless work. A position-based cursor would avoid this but requires tracking per-event state and comparing against it on every ingest, which adds complexity not justified at current scale.

### Lock and crash recovery

`Ingestion::Lock` uses Redis `SET key NX EX 90` — acquire-or-skip with a 90-second TTL. The `ensure` block releases the lock on clean exit. If the worker process is killed mid-poll, the lock auto-expires and the next scheduled run proceeds.

**Tradeoff**: the 90-second window means a crashed job's partial writes sit in the database for up to 90 seconds before the next run can pick up where it left off. The partial writes are idempotent, so no corruption results, but an in-progress batch may be re-started from the beginning of the page rather than from the point of failure. This is acceptable: the GitHub public events page is small (≤30 events), so re-processing an entire page is cheap. If poll cycle latency ever consistently approached 90 seconds, the TTL should be raised to match.

### Preventing unbounded growth

- **Row level**: unique constraints on `github_event_id` (events tables) and `github_id` (enrichment tables) cap each entity to one row regardless of re-ingestion frequency.
- **Job level**: `sidekiq-unique-jobs` with `lock: :until_executed` ensures only one enrichment job per `github_id` exists in the queue at a time, so fan-out from sustained polling does not pile up.
- **Data retention**: `raw_events` and `push_events` are append-only with no TTL. Volume growth is bounded by the GitHub event stream rate, not by re-ingestion. A retention or archival policy is deferred until query latency or storage costs justify it.

---

## Testing Strategy

### Framework and tooling

Minitest with `factory_bot_rails` for fixtures, VCR + WebMock for HTTP cassettes, and `sidekiq/testing` in fake mode. Tests run in a single process (`parallelize(workers: 1)`) because Sidekiq's fake queues and the shared Redis key `github:rate_limit` are global state that parallel workers would corrupt.

### Test layers

**Unit** (`test/models/`, `test/services/`): pure logic with no network calls. Covers `PayloadProjector` (snapshot-style golden fixture), `Actor#stale?`, model validations and unique constraints, `PollState` CRUD methods, `TokenBucket` and `RateLimitState` middleware behavior against a real Redis instance, and `Ingestion::Lock` acquire/release/crash semantics.

**Job** (`test/jobs/`): each job in isolation with stubbed HTTP via VCR cassettes or WebMock stubs and a real database. Covers the full lifecycle of `PollJob`, `ActorJob`, `RepoJob`, `MirrorAvatarJob`, and `Storage::PurgeJob`.

**Integration** (`test/integration/`): two suites that cut across layers. `IdempotencyTest` calls `Runner.persist` directly to verify upsert behavior. `PollJobIntegrationTest` runs `PollJob#perform` end-to-end and asserts row counts, enrichment job fan-out, and `poll_state` advancement in one place.

### What was chosen and why

- **VCR cassettes over live HTTP**: reproducible, fast, no rate-limit dependency. Cassettes are checked in so the suite runs offline and in CI.
- **Real PostgreSQL for all tests**: catches constraint violations and SQL edge cases that mocks would silently pass. The test service migrates before each run.
- **Real Redis for all tests**: `TokenBucket` and `RateLimitState` read and write Redis keys; in-memory stubs would decouple the tests from the actual coordination mechanism.
- **`Sidekiq::Testing.fake!` globally, `.inline!` locally**: fake mode gives deterministic queue inspection for most tests. The `Storage::PurgeJob` test opts into `inline!` for the purge call only so `purge_later` executes synchronously and the avatar detachment can be asserted directly.
- **No mocks on `Github::Client`**: the middleware stack is tested end-to-end through VCR, so a mock would skip the middleware integration and miss issues like an ETag not being threaded correctly.

### What was not tested

- The Prometheus metrics increment (increments happen but counter values are not asserted — the registry is process-global and would need resetting between tests).
- Concurrent-thread safety of `Ingestion::Lock` — the lock test uses nested same-process calls, which is deterministic and catches the real contract (`NX` semantics) without the flakiness of a multi-goroutine timing test.
- The `ConditionalGet` middleware — it is a pass-through with no logic, so there is nothing to assert beyond "it calls the next middleware," which is covered implicitly by every VCR-backed job test.
