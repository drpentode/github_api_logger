# Design Brief: GitHub Ingest Service

## Problem Understanding

The goal is an unattended service that continuously ingests GitHub public push events, enriches them with actor and repository metadata, and stores everything durably for future querying and analysis. Key constraints: no authenticated token (unauthenticated limit of 60 requests/hour), must survive restarts cleanly, and must handle the expected failure modes — rate exhaustion, malformed events, transient network errors — without operator intervention.

## Proposed Architecture

Rails 8.1 API backed by PostgreSQL and Sidekiq. A single cron job fires every minute; after each successful poll, enrichment and avatar mirroring happen asynchronously on separate queues. PostgreSQL is the system of record for all event data and poll state. Redis holds the distributed poll lock, the current rate-limit window, and the metrics counters (shared across all containers). MinIO (S3-compatible) holds actor avatars.

```
GitHub API → PollJob (ingest queue, every minute)
               ↓ upserts raw_events + push_events
               ↓ enqueues ActorJob + RepoJob per event
           ActorJob (enrich queue)
               ↓ upserts actors
               ↓ enqueues MirrorAvatarJob
           RepoJob (enrich queue)
               ↓ upserts repositories
           MirrorAvatarJob (avatars queue)
               ↓ downloads from CDN → uploads to S3/MinIO
           Storage::PurgeJob (daily)
               ↓ purges avatars for stale, inactive actors
```

## Data Modeling

Two-layer approach: `raw_events` stores verbatim JSONB payloads for audit and future re-projection; `push_events` stores extracted, typed columns for queryability without JSON operators. `actors` and `repositories` are enrichment tables with a 24-hour staleness TTL. Poll state (ETag, `last_polled_at`, `rate_remaining`, `rate_reset_at`) lives in `poll_states` for durability and SQL inspectability. `RateLimitState` middleware also writes the current rate window to Redis (`github:rate_limit`) so `TokenBucket` can read it without a database query; the Redis copy is rebuilt from API response headers on the next successful call after a flush.

`github_event_id` carries a unique index on both `raw_events` and `push_events`; `github_id` does the same on `actors` and `repositories`. All writes use `upsert_all` with `unique_by:` so duplicate ingestion — from a restart, a manual re-run, or a cron race — is silently collapsed at the database layer.

## Rate Limit and Durability Handling

`RateLimitState` middleware writes the `x-ratelimit-remaining` and `x-ratelimit-reset` response headers to Redis after every API call. `TokenBucket` middleware reads them before every outbound call: if `remaining = 0` and `reset_at` is in the future, it raises `Github::RateLimitExceeded` before touching the network. `ApplicationJob` rescues this and calls `retry_job(wait: reset_at - Time.current + jitter)`, scheduling the job at the exact reset window without burning a Sidekiq retry slot.

The ETag on `/events` prevents wasteful polling: 304 responses consume no rate budget and trigger no downstream work.

## Idempotency and Restart Safety

Every write path is safe to replay. `upsert_all` with `unique_by: :github_event_id` collapses duplicate ingestion at the database layer — restarts, manual re-runs, and cron races all produce the same result. `upsert_all` was chosen over insert-ignore because it overwrites on conflict: a crashed worker that wrote a partial row will self-correct on re-run; insert-ignore would silently discard the correction.

Enrichment deduplication is handled at the queue layer. `ActorJob` and `RepoJob` use `sidekiq-unique-jobs` with `lock: :until_executed, on_conflict: :reject`, so re-enqueueing the same actor or repo after an ETag miss drops the duplicate job before it reaches a worker. A 24-hour staleness TTL (`last_enriched_at`) means already-enriched actors skip the API entirely on re-run.

A 90-second distributed lock (`SET key NX EX 90`) prevents the cron service and a manual trigger from running `PollJob` concurrently. If a worker crashes mid-poll, the lock auto-expires and the next scheduled run proceeds cleanly.

**ETag resume vs position cursor.** ETags are the coarser option: if the CDN drops the ETag, the whole page re-processes and enrichment jobs are re-enqueued redundantly. A position-based cursor (tracking the last-seen event ID) would avoid the re-enqueue cost but requires per-event state and adds complexity not justified at this scale. The `upsert_all` guarantee makes the ETag approach safe regardless.

## Key Tradeoffs and Assumptions

**Eventual consistency.** Enrichment runs after ingest. Push events may reference actor/repo rows that don't exist yet; the optional `belongs_to` associations handle this. Analysis queries should account for the lag.

**Unauthenticated rate limit.** At 30 push events/page with 2 enrichment calls each, a full page costs up to 61 requests — right at the 60/hour limit. In practice the deduplication and TTL described above reduce this significantly.

## Testing Strategy

Minitest with VCR cassettes (reproducible, offline, rate-limit-free), real PostgreSQL and Redis (catches constraint violations and coordination bugs that mocks miss), and Sidekiq in fake mode. Four layers: unit (pure logic, no HTTP), job (VCR + real DB per job), integration (full `PollJob` lifecycle and idempotency), and model (validations, `PollState` methods, `Actor#stale?`). Chose to test most things since writing tests with Claude Code is trivial, the test suite takes only a few seconds to run, and all aspects of the system could be quickly tested.

## What Was Intentionally Not Built

- Authenticated GitHub access (excluded per requirements)
- Multi-page event history (the public events endpoint returns a single page)
- Soft-delete or TTL on `raw_events` / `push_events`
- Multi-tenancy or per-repository poll state
- Cursor-based pagination on the read API (`/events` returns newest N, sufficient for the stated goal)
