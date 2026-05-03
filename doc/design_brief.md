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

### Idempotency by design

All writes use `upsert_all` with `unique_by: :github_event_id`. Duplicate events — from overlapping poll windows, restarts, or manual re-runs — produce no new rows and no errors. There is no optimistic locking or version counter; the GitHub event ID is the natural idempotency key.

### What was not modeled

- No soft-delete or archival columns. Events are append-only; nothing is ever updated in `raw_events` or `push_events` after initial write.
- No multi-tenancy. A single `poll_states` row is sufficient for polling a single unauthenticated stream.
- No pagination cursor on `push_events`. The `recent` scope returns the newest N rows; cursor-based pagination is deferred until a concrete query volume justifies it.
