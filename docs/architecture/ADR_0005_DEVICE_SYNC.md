# ADR 0005: Device Sync Through A Server Change Log

## Status

Accepted. Extends ADR 0004 from one device's open sessions to every device and every record.

## Date

November 25, 2026

## Context

People use Fractal Goals in several browsers, a Mac app and (next) an iPhone app, often without signal.
ADR 0004 made writes inside an open session safe on one device. Devices still only saw each other's
changes by refetching, and nothing decided what happened when two offline devices edited the same thing.
Each device needed a way to learn exactly what changed since it last looked, and a rule for edits that
crossed.

## Decision

The server stays the only source of truth and the hub: devices never talk to each other. Devices read
a per-user change feed and write through the ordinary REST routes.

### The change log (`models/sync.py`)

- `SYNC_ENTITIES` names the entities a device keeps (goal, session, note, program, template, activity,
  and so on), and `SYNC_CHILDREN` maps every child table onto the entity it belongs to. A session's sets
  change the session; a goal's conditions change the goal.
- Statement-level triggers on every synced table write one `sync_changes` row per changed entity:
  owner, entity, root and `pg_current_xact_id()`. They look rows up by id array with
  `plan_cache_mode = force_custom_plan`, so a plan cached while tables were small can't scan whole
  tables later (migration `e5d9b2a7f3c8`).
- The demo account is never logged.
- **Classification gate.** Every table reachable from a fractal is synced or listed in `SYNC_EXCLUDED`
  with a reason; `tests/integration/test_sync_feed_api.py` fails otherwise. The same file checks that
  every path follows a real foreign key and that the migration's triggers match the models.

### Positions are transaction ids, not a sequence

A sequence value is taken before commit, so a slow transaction could commit after a device has read
past its number, and that change would be lost. Instead the feed only returns changes whose
transaction id is below `pg_snapshot_xmin(pg_current_snapshot())`, the oldest transaction still
running. Nothing can still appear below that bound. It needs no lock.

The cost is that any long transaction on the database server holds the feed back until it finishes:
the change is late, never lost.

### Reading: `blueprints/sync_api.py`, `services/sync_feed_service.py`

- `GET /api/sync/snapshot?page=` returns everything the user can read, entity type by entity type,
  page by page. The bound is fixed before the first page, so anything that changes while paging is
  also in the feed. The last page carries the cursor to read changes from.
- `GET /api/sync/changes?cursor=` returns changes after the cursor, ordered by
  `(xid, entity_type, entity_id)`. Each change carries the entity in its canonical serializer's shape,
  read when the page is served, or `deleted: true` when there is no live, visible entity. That also
  covers everything under a deleted fractal. `view=ids` returns only names, for clients that refetch
  their own reads.
- `GET /api/sync/cursor` is "now", for a client that has just read what it shows.
- Pages hold at most `limit` changes (default 100, at most 200) and stop growing past `PAGE_BYTES`
  (2 MB), always holding at least one. A goal goes out without its children, so a page loads only its
  own goals, never their fractal.
- Each change carries `origin`, the `X-Client-Instance` of the app instance that wrote it, so a device
  can skip refetching its own writes.

### The cursor's lifetime

- The cursor is an opaque base64 of `[epoch, xid, entity_type, entity_id]`.
- Log rows older than `SYNC_CHANGE_RETENTION_DAYS` (30) are pruned, and the **horizon** moves past them
  in the same transaction.
- A cursor at or behind the horizon, ahead of the bound, or from another epoch gets 410
  `sync_reset_required`. The device then takes a fresh snapshot and keeps its unsent writes.
- **After any database restore, `reset_sync_epoch` must run.** Transaction ids restart, so old cursors
  would point into a different history. A new epoch sends every device to a snapshot.

### Writing: the ordinary REST routes, replayed

There is no separate `/api/sync/ops` endpoint; it would have duplicated every route's validation.

- Devices queue the same requests the online app sends, each with an `Idempotency-Key`, and replay
  them in order (ADR 0004's outbox; the Mac and iPhone keep the queue in files or a database they own).
- **Creates take client ids**, so an offline create never conflicts and later queued writes can name
  it. A queued write waits for any queued write that creates an id it mentions.
- **Field merges** (`blueprints/sync_merge.py`, `services/sync_merge_service.py`). An update may carry
  `_base` (what each field held when the edit began) and `_edited_at`.
  - A field still holding its base value is simply updated.
  - A field that was resent unchanged is not an edit at all.
  - When another edit changed the field too, the later edit, by when the person made it (clamped to the
    server's clock), is kept. The other value goes into `sync_conflicts`, which Settings → Sync lists
    with a Restore.
  - Only free-standing values merge (`MERGE_FIELDS`: names, descriptions, deadlines, note text,
    colours). Structural edits keep their existing version checks and 409s.
- **Lists inside a session merge.** A save sends the sets and values it began from (`base_sets`,
  `base_metrics`), so sets logged on two devices are all kept. The same set edited on both keeps the
  last to arrive.
- **Online-only:** deletes (they cascade to children another device may have added), completing a goal
  (until the server accepts the time it was done), programs (calendar rules can refuse a change, and a
  refusal days later is worse than now), activity edits (their metrics can't be merged) and anything
  that needs signal to make sense. Offline, these fail at once rather than queueing.
- Invariants stay on the server. Two offline session starts: the second waits for the first to
  finish, and the sync indicator offers to finish it.

### Telling devices something changed

Clients poll `changes` (or `view=ids`) every 15 s while visible, and on launch, foreground and
reconnect. There is no SSE stream: it would hold a Gunicorn worker per open tab. A poll with nothing
new is one indexed read.

### Version skew

Apps send `X-Client-Platform` and `X-Client-Build`. Below `MIN_SUPPORTED_BUILDS[platform]` the API
answers 426 `client_update_required` (`blueprints/client_version.py`); the app shows an update screen
and keeps its queue. Feed pages carry `protocol` (`SYNC_PROTOCOL`).

## Consequences

- One write path: every rule, reconcile and domain event runs for synced writes exactly as online.
- The feed is per entity, in the shape the app already renders, so a device needs no second model.
- Some changes stay online-only, by choice, and the client must say so at once.
- Tests that own the guarantees:
  - `tests/integration/test_sync_feed_api.py`: classification, a feed replayed over a snapshot equals a
    fresh read, late commits, pruning and restores, page size.
  - `tests/integration/test_sync_writes_api.py`: merges and conflict records.
  - `tests/integration/test_sync_two_devices.py` over `tests/fixtures/sync_merge_cases.json`: two
    devices against the real server.
  - `client/src/offline/__tests__/outbox.chaos.test.js`: the queue under faults.
