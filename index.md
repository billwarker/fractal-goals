# Fractal Goals — Codebase Index

> A map, capped at 12 KB (`scripts/check_agent_docs.py`). Read this, then only the domain page you need.
> Change it when ownership, a core workflow or an invariant changes. Feature detail goes in the domain
> page; delivery history goes in `planning/`. Working rules are in [AGENTS.md](AGENTS.md).

## Product and runtime

Fractal Goals is a goal and practice tracker built around a five-level goal hierarchy. Sessions capture
execution; activities, templates, programs, completion conditions, progress, notes and analytics provide
structure and evidence.

- Backend: Flask on port 8001, PostgreSQL, SQLAlchemy, Alembic
- Web: React/Vite on port 5173, TanStack Query, CSS modules
- iPhone: SwiftUI (`apple/`). Mac: a Tauri 2 shell around the web build (`desktop/`)
- Liveness: `/health` and `/api/healthz`; database readiness: `/api/readyz`
- Direct local `python app.py` startup applies pending migrations; imports and WSGI discovery do not

## Domain pages

| Working on | Read | Main code |
|---|---|---|
| Goals, conditions, SMART, reviews, sequences, timeline, FlowTree | [goals](docs/domains/goals.md) | `services/goal_*`, `blueprints/goals_api.py`, `client/src/components/goals/`, `goalDetail/`, `flowTree/` |
| Sessions, templates, activities, tags, timers, circuits, progress | [sessions](docs/domains/sessions.md) | `services/session_*`, `activity_*`, `progress_service.py`, `timer_service.py`, `components/sessionDetail/` |
| Programs, calendar, blocks, dated plans | [programs](docs/domains/programs.md) | `services/program_*`, `components/programs/`, `pages/ProgramCalendarPage.jsx` |
| Notes, filters, pins | [notes](docs/domains/notes.md) | `services/note_*`, `components/notes/` |
| Charts, saved views, history reads | [analytics](docs/domains/analytics.md) | `services/analytics_*`, `components/analytics/`, `goalCharts/` |
| Attachments, Drive and Dropbox | [media](docs/domains/media.md) | `services/media_service.py`, `storage_*`, `blueprints/storage_api.py` |
| Outbox, offline, device sync, device sign-in, API contract, Mac | [sync](docs/domains/sync.md) | `client/src/offline/`, `client/src/sync/`, `services/sync_feed_service.py`, `contracts/`, `desktop/` |
| Accounts, admin, usage analytics, support access, logs, settings | [admin](docs/domains/admin.md) | `services/admin_*`, `blueprints/auth_api.py`, `components/admin/`, `components/settings/` |
| Landing page, live demo | [landing-demo](docs/domains/landing-demo.md) | `client/src/demo/`, `components/landing/`, `services/landing_publish_service.py`, `demo_*` |
| iPhone app, cross-platform gate | [iphone](docs/domains/iphone.md) | `apple/FractalKit/`, `apple/PARITY.md` |
| Theme, brand, loading states, layout, overlays | [web-client](docs/domains/web-client.md) | `client/src/design-tokens.css`, `components/atoms/`, `common/`, `layout/` |
| In-app AI assistant and MCP | [ai-agents](docs/domains/ai-agents.md) | `agent_adapter/`, `services/agent_*` |
| Tests, CI and quality gates | [testing](docs/domains/testing.md) | `run-tests.sh`, `tests/`, `client/e2e/`, `.github/workflows/` |

Exact interaction and layout contracts: [UI behaviour contracts](planning/ui-contracts-reference.md).

## Architecture

### Backend

`request → blueprint → validation → service → serializer → response`

- `blueprints/` owns HTTP/auth/response concerns and stays thin.
- `validators/` owns request schemas and validation decorators by domain.
- `services/` owns business rules, tenant checks, transactions, domain events, and read models. Large
  services compose private `_<domain>_*.py` modules behind a stable public module.
- `models/` owns relational shape and ORM relationships.
- `migrations/` is append-only Alembic history.

Services are the canonical mutation boundary. Ownership is rooted in user-owned fractals; soft-deleted
rows do not contribute to current state. Domain events emit only after successful commit or through an
explicit pending-event queue.

### Web

`page/component → query or mutation hook → shared query key → API module`

- `client/src/pages/` owns route composition.
- `client/src/components/` owns reusable UI and feature views.
- `client/src/hooks/` owns server-state orchestration and invalidation.
- `client/src/contexts/` owns auth, theme, header, and lightweight UI coordination.
- `client/src/utils/` owns API adapters, normalization, formatting, and pure view models.

Remote records live in TanStack Query, never mirrored into context or local storage. In-session writes go
through the per-user outbox in `client/src/offline/`.

### Across platforms

Rules that run in more than one place (Python, JavaScript, Swift) are checked against one shared set of
cases in `tests/fixtures/`. Change the fixture and every port together.
`docs/api/openapi.json` is the API's published contract; a serializer field is added to
`contracts/entities.py` in the same change.

### Decisions and runbooks

- [PostgreSQL-first persistence](docs/architecture/ADR_0001_POSTGRES_FIRST.md)
- [React Query as the client data layer](docs/architecture/ADR_0002_REACT_QUERY_CANONICAL_DATA_LAYER.md)
- [Analytics service ownership](docs/architecture/ADR_0003_ANALYTICS_SERVICE_TOPOLOGY.md)
- [Device-first writes for open sessions](docs/architecture/ADR_0004_OFFLINE_SESSION_OUTBOX.md)
- [Device sync](docs/architecture/ADR_0005_DEVICE_SYNC.md) and [native clients](docs/architecture/ADR_0006_NATIVE_CLIENTS.md)
- [Database migration policy](docs/architecture/MIGRATION_POLICY.md)
- [Backup and restore runbook](docs/architecture/BACKUP_RESTORE_RUNBOOK.md)
- [Proxy and sessions runbook](docs/architecture/PROXY_AND_SESSIONS_RUNBOOK.md)
- [Engineering quality policy](docs/architecture/ENGINEERING_QUALITY_POLICY.md)

## Repository map

- `app.py`, `config.py`, `extensions.py`, `request_identity.py` — application/runtime setup
- `blueprints/`, `validators/`, `services/`, `models/`, `contracts/`, `migrations/` — the backend
- `client/` — React application; `client/e2e/` its browser tests
- `apple/` — the iPhone app: `FractalKit` (its code and tests), `App` (the XcodeGen target), `PARITY.md`
- `desktop/` — the Mac app's shell around the client build ([README](desktop/README.md))
- `agent_adapter/` — the isolated MCP adapter
- `tests/unit`, `tests/integration`, `tests/performance`, `tests/e2e` — backend verification layers
- `docs/domains/` — current behaviour by area; `docs/architecture/` — standing decisions and runbooks
- `planning/` — feature specs, audits, and delivery records (history, not always current behaviour)
- `scripts/`, `run-tests.sh` — operational and quality tooling

## Practical invariants

- Preserve tenant isolation and soft-delete filters in every new query.
- Claim single-use credentials (reset tokens, invites, OAuth codes) atomically: one conditional
  UPDATE, or a row lock with the unused-check repeated under it.
- Revoke sessions (`revoke_user_sessions`) in the same transaction as any credential or
  account-status change.
- Catch the failure you expect; `except Exception` is reserved for containment boundaries.
- Keep routes thin and transactions/events service-owned.
- Reuse canonical serializers, formatters, query keys, and domain evaluators.
- Eager-load what `serialize_goal` reads with `goal_serializer_relationship_loaders()` (nestable
  under `Goal.children` / `Session.goals`); return subtrees via `GoalService.load_goal_subtree`.
- Goal payload top-level fields are canonical; `attributes` holds only fields that exist nowhere
  else. Client code reads goals through `utils/goalNodeModel.js` accessors (top-level first).
- Bound date ranges, pagination, query count, and payload size at API boundaries.
- Add neighbouring boundary cases for every classifier, count, state, and cursor fix.
- Remove retired adapters and render paths when their replacement becomes canonical.
- Treat destructive schema work as an explicit, backed-up rollout decision.
- Planned values are snapshots: sessions keep the prescription they started with, plans keep the
  template revision they copied, and neither ever becomes target or completion evidence.
