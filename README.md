# GitHub Ingest Service

Ingests GitHub public push events, enriches them with actor and repository data, and stores everything in PostgreSQL with avatars mirrored to object storage.

## Requirements

- Docker Desktop (macOS) or Docker Engine + Compose v2 (Linux/WSL)
- Ports 3000, 5432, 6379, 9000, 9001 available on localhost

## Start the system

```bash
docker compose up --build
```

This starts seven services: `web`, `worker`, `cron`, `db` (PostgreSQL), `redis`, `minio`, and `minio-init`. `minio-init` is a one-shot container that creates the `avatars` bucket and exits. The schema is prepared automatically on first boot.

The cron service begins polling `https://api.github.com/events` once per minute automatically. No authenticated token is used; the unauthenticated rate limit is 60 requests/hour.

## Run ingestion manually

```bash
docker compose run --rm ingest
```

## Run tests

```bash
docker compose run --rm test
```

The test service migrates the test database, runs the full Minitest suite, and exits. All tests run in a single process against real PostgreSQL and Redis (isolated to Redis db 1). Expected output: green, under two seconds.

## Verify it's working

**Logs** — structured JSON appears once per minute:

```bash
docker compose logs -f web cron worker
```

Look for lines containing `"event":"poll","outcome":"ok"`. Each line includes `events_seen` and `pushes` counts.

**Database** — after 60 seconds, push events should be accumulating:

```bash
docker compose exec db psql -U github_ingest github_ingest_development \
  -c "SELECT count(*) FROM push_events;"
```

**Health check**:

```bash
curl http://localhost:3000/healthz
# {"last_polled_at":"...","fresh":true}
```

Returns `503` if the last successful poll was more than 5 minutes ago.

**Metrics** (Prometheus text format, counters backed by Redis):

```bash
curl -s http://localhost:3000/metrics | grep poll_success_total
# poll_success_total 3.0
```

**Events API**:

```bash
curl -s http://localhost:3000/events | jq '.[0]'
```

Returns structured push event fields: `github_event_id`, `repo_github_id`, `push_id`, `ref`, `head_sha`, `before_sha`, `occurred_at`.

**Sidekiq dashboard** — `http://localhost:3000/sidekiq` (login: `admin` / `admin`)

Shows the `ingest`, `enrich`, and `avatars` queues. Enrichment jobs fan out after each successful poll.

**MinIO console** — `http://localhost:9001` (login: `minioadmin` / `minioadmin`)

Actor avatars are mirrored into the `avatars` bucket as each enrichment job completes.

## Expected timing

| Event | When |
|---|---|
| First push events in DB | ~60 seconds after `docker compose up` |
| Actor/repo enrichment complete | 2–5 minutes (background queue) |
| Avatars in MinIO | After enrichment, as `MirrorAvatarJob` drains |
| Avatar purge (stale actors) | Daily at 04:00 UTC via `Storage::PurgeJob` |

The unauthenticated GitHub rate limit (60 req/hour) applies to `/events` and enrichment API calls. The service handles exhaustion gracefully: `TokenBucket` middleware detects a depleted limit in Redis and reschedules the job to run after the reset window rather than burning retries.

## Architecture overview

See the **[Design Brief](doc/design_brief.md)** for data modeling decisions, enrichment strategy, idempotency tradeoffs, and testing strategy.

```
GitHub API
    │
    ▼
Ingestion::PollJob          (cron, every minute)
    │  writes raw + structured rows via upsert_all
    │  enqueues per-event enrichment
    ▼
Enrichment::ActorJob        (enrich queue)
    │  fetches /users/:login
    │  upserts actors
    │  enqueues avatar mirror
    ▼
MirrorAvatarJob             (avatars queue)
    │  downloads from CDN, uploads to S3/MinIO
    │  skips if upstream ETag unchanged
Enrichment::RepoJob         (enrich queue)
    │  fetches /repos/:owner/:repo
    │  upserts repositories
    ▼
Storage::PurgeJob           (daily, avatars queue)
    │  purges avatars for actors absent from recent push events
```
