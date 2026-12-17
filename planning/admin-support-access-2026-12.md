# Admin support access: S+ rebuild

## Context

You looked at a friend's account in admin read-only mode and saw "Failed to load templates", plus goal icons that differ between the fractal tree and the goal timeline. An audit found these come from admin mode, not your friend's account. Today admin access is two URL query parameters (`admin_user_id`, `admin_mode`) that:

- the client adds to requests only while they are still in the page URL ([core.js:187-204](client/src/utils/api/core.js#L187-L204)). No in-app link keeps them, so the first click through the nav quietly turns you back into yourself, and root-scoped pages 404.
- the server honours only on routes with `root_id` in the **path**, or `/api/analytics` ([auth_api.py:207-252](blueprints/auth_api.py#L207-L252)). Other routes (`/api/goal-levels?root_id=`, `/api/goals/<id>/metrics`, sync, reminders, feature flags, the fractal list) run as the admin. That is why the tree draws the admin's level icons while the server-built timeline draws the friend's.

Other problems the audit found:

- Read-only mode shows every edit control, and attempted writes fail with a 403.
- Read-write outbox writes pick up the admin params when they are *sent*, so a write sent after you navigate away goes out as you, 404s, and is lost.
- The friend's data is saved to IndexedDB under the admin's user id.
- Every GET writes and commits an audit row.
- Read-write changes look like the owner's own edits.

Separately, the goal "Timeline calendar could not be loaded" error isn't explained by admin mode, so it may affect your friend too.

Goal: admin access that is correct (the app behaves exactly as it does for the owner), contained (nothing leaks onto the admin's device or into the admin's own account), honest (writes are marked as support changes), and enforced by tests so new routes can't regress it.

Decisions you made: read-write changes show a "Changed by support" marker, and read-only views stay silent (still audited). Read-write mode keeps its current capability: no reason prompt, no shortened expiry.

## Grade of the current implementation: **D**

| Area | Grade | Why |
|---|---|---|
| Correctness | F | Breaks on the first in-app navigation. Non-root routes and query-param roots run as the admin. Icons, metrics and templates are wrong or fail. |
| Containment and privacy | D | The friend's data is persisted into the admin's IndexedDB cache. The admin's own sync changes are merged into the view. Query keys don't separate the two identities. |
| Read-only UX | D- | No read-only state: edit controls show and writes error out. The banner disappears silently. |
| Write safety | D | Outbox replays can lose the friend's identity. Writes aren't attributable in the owner's history. |
| Auditability | C | The audit fails closed (good) but writes one committed row per request, including reads, so the useful signal is buried. |
| Server design | C | Mutating `current_user.id` on the admin's own User object keeps the admin's other attributes. Identity is an opt-in per route shape, not a policy. Nothing like the demo's URL-map test exists. |
| Tests | C- | One integration test covers GET plus POST on a root route. Nothing covers navigation, non-root routes, or the client. |

The live demo (`blueprints/demo_access.py`, `client/src/demo/demoMode.js`) already solves most of this for a read-only visitor: an endpoint allowlist checked by a URL-map test, a client write guard, and no outbox, persisted cache or service worker. The rebuild reuses that pattern.

## Target design (S+)

### 1. Server: support sessions replace query params

**New model** `AdminSupportSession` in [models/user.py](models/user.py), next to `AdminAuditEvent`:
- Columns: `id` (uuid), `actor_user_id`, `target_user_id` (both FK `SET NULL`), `mode` (`read_only` | `read_write`), `root_id` (the fractal it was opened on, informational), `started_at`, `expires_at`, `ended_at`.
- Default lifetime 8 h; ending is explicit via Exit.
- Alembic migration (append-only, per `docs/architecture/MIGRATION_POLICY.md`).

**Endpoints** in `blueprints/admin_api.py` (admin-only, through a new `services/admin_support_service.py`):
- `POST /api/admin/support-sessions {user_id, mode, root_id}` writes **one** `support_session_started` audit event and returns `{id, mode, expires_at, target: {id, username}}`.
- `GET /api/admin/support-sessions/<id>` lets the client re-validate after a reload.
- `POST /api/admin/support-sessions/<id>/end` writes a `support_session_ended` audit event.

**Transport:** the client sends the session id in an `X-Support-Session` header, not in the URL. This drops `admin_user_id` / `admin_mode` handling from `token_required`. Old URLs are simply ignored, with no compatibility shim.

**`token_required`** ([auth_api.py](blueprints/auth_api.py)) calls a new `authorize_support_request(db_session, current_user, session_id, view_kwargs)` in `blueprints/support_access.py`, mirroring `authorize_demo_request`. The forced-password and legal gates stay on the actor, as they do now. The function:
- checks the session's actor is the current user, it hasn't expired or ended, and the actor is still an admin;
- checks the target is active (`is_active`);
- checks the endpoint is allowed (see below);
- in `read_only`, refuses non-GET/HEAD requests (keeping the `/api/analytics/query/run` POST exception) with `code: 'support_read_only'`;
- validates `root_id` from the path **or** the `root_id` query param (covers `goal_levels.get_goal_levels`) against the target;
- returns the **target `User`** (expunged, as `get_current_user_for_token` does) as `current_user`, replacing the `current_user.id = …` mutation. This also gives the target's own `preferences`;
- sets `g.support_session_id`, `g.admin_actor_user_id`, `g.admin_target_user_id` and `g.admin_mode` (existing names, so the [storage_api.py:46](blueprints/storage_api.py#L46) check keeps working).

**Endpoint policy (fail closed):** `blueprints/support_access.py` defines `SUPPORT_DENIED_ENDPOINTS` / `SUPPORT_DENIED_BLUEPRINTS`:
- Denied: `admin`, `auth` (me/preferences/password/devices/sessions), account routes, `storage`, `agent*`, `sync` conflict resolution, `telemetry`, `device_auth`.
- Everything else that is `@token_required` runs as the target, so user-wide reads (goal levels, feature flags, fractal list, reminders, sync cursor and changes) all reflect the friend.
- New test `tests/integration/test_support_access.py` walks the URL map like `test_demo_access.py` and fails if any `requires_token` endpoint is neither allowed nor denied, which forces new routes to be classified.

**Audit volume:** reads are covered by the single session-start row. Each **write** in read-write mode adds one `support_write` audit event (method, endpoint, path, root_id, session id), written fail-closed before the handler, as today.

### 2. Server: attribute support writes

- Capture the actor where domain events are created: `Event` reads `g.support_session_id` / `g.admin_actor_user_id` when it is constructed inside a request (find the constructor in the events module that `services/event_logger.py` consumes).
- Migration adds a nullable `event_logs.support_session_id` column (FK to `admin_support_sessions`, `SET NULL`). `event_logger` writes it in both `EventLog(...)` sites.
- The owner sees only a boolean: the Logs serializer and the goal timeline payload (`services/goal_timeline_service.py` `append_entry`) expose `changed_by_support: true` and never the admin's identity.
- Client: a small "Changed by support" chip in the Logs page row and in `GoalTimelineEntries.jsx`, reusing the existing badge atom from the component catalogue.

### 3. Client: one support-session owner, demo-style containment

**New `client/src/support/supportSession.js`**, a process-wide switch shaped like `demoMode.js`:
- `getSupportSession()` / `setSupportSession()`.
- `shouldBlockSupportRequest(config)`: read-only mode blocks writes before sending, like `shouldBlockDemoRequest`, and dispatches `support:write_blocked`.
- `SupportReadOnlyError`.

**Persistence:** the session lives in `sessionStorage` (try/catch), so it survives reloads in that tab but not new tabs. It is **not** stored in the URL, which fixes the navigation bug by construction.

**`core.js` request interceptor:**
- Replace the URL-param block with: when a session is active, set `X-Support-Session` on `/api/` requests except `/api/admin/` and `/api/auth/`.
- Run the read-only guard first, like the demo guard.
- Map `support_session_expired` / `support_read_only` responses to ending the session cleanly with a toast.

**Entering a session** (`Admin.jsx` `openFractal`):
1. `POST` the support session.
2. `queryClient.clear()`.
3. `setSupportSession()`.
4. Navigate to `/${rootId}/goals` with clean URLs.

**Exiting** (banner's Exit button, expiry, or logout) runs the end endpoint, then `queryClient.clear()`, then navigates to `/admin`. Clearing on both sides is what makes per-root query keys safe without adding identity to every key.

**Containment:** `OutboxProvider` ([OutboxContext.jsx:19](client/src/offline/OutboxContext.jsx#L19)) treats an active support session like the demo (`userId = null`). That means no outbox, no persisted query cache and no service worker registration while viewing, so writes in read-write mode go direct and synchronously, carrying the header. Also gate as the demo does:
- theme sync (`ThemeContext`);
- `useFlowTreePreferences` device copy;
- `useSyncConflicts`;
- `useStorageConnections` / attachments (the server denies these anyway);
- `NativeShellBridge` reminders.

**Read-only UI:** add `useSupportSession()` and extend whatever the demo uses to hide write affordances. Where the demo relies on the guard plus `DemoWritePrompt`, add a central `useCanEdit()` (false in demo or read-only support) and apply it to the visible create/edit/delete entry points first:
- goal tree "+ Add …" links;
- goal detail edit;
- session start;
- template create/edit;
- activity create;
- notes composer.

Any write that slips through is caught by the guard, and one quiet toast explains it (mute duplicate caller toasts the way `isQuietAfterBlockedWrite` does).

**Banner:** move the `AppRouter` banner ([AppRouter.jsx:242](client/src/AppRouter.jsx#L242)) to read from the session store. It names the target ("Viewing @friend · read-only · Exit") and stays on every route while the session is active. The Selection page and fractal switcher show the **target's** fractals, because `goals.get_all_fractals` now runs as the target.

### 4. The calendar error (investigate first)

The goal activity heatmap failed while the timeline beside it loaded. Before the rebuild:
- reproduce with an integration test for `GET /<root>/goals/<id>/activity-heatmap` on a goal created today, with `include_children=true`, with and without children, and with the client's default params;
- check the server logs for the real response.

If it's a genuine bug, fix it in `GoalTimelineService.get_goal_activity_heatmap` ([goal_timeline_service.py:86](services/goal_timeline_service.py#L86)) and add the test. This one may be affecting your friend directly.

### 5. iPhone app

The iPhone app (`apple/`) has no admin view, so no parity work is needed. Note it in `apple/PARITY.md` as web-only.

## Critical files

- Server:
  - [blueprints/auth_api.py](blueprints/auth_api.py)
  - new `blueprints/support_access.py`
  - [blueprints/admin_api.py](blueprints/admin_api.py)
  - new `services/admin_support_service.py`
  - [models/user.py](models/user.py), plus `EventLog` in [models/common.py](models/common.py)
  - [services/event_logger.py](services/event_logger.py)
  - the events module (`Event`)
  - [services/goal_timeline_service.py](services/goal_timeline_service.py)
  - the logs serializer
  - two Alembic migrations
- Client:
  - [client/src/utils/api/core.js](client/src/utils/api/core.js)
  - new `client/src/support/`
  - [client/src/pages/Admin.jsx](client/src/pages/Admin.jsx)
  - [client/src/AppRouter.jsx](client/src/AppRouter.jsx)
  - [client/src/offline/OutboxContext.jsx](client/src/offline/OutboxContext.jsx)
  - `ThemeContext`, `useFlowTreePreferences`, `useSyncConflicts`, `NativeShellBridge`
  - `GoalTimelineEntries.jsx` and the Logs page row
  - write entry points via `useCanEdit()`
- Docs:
  - `index.md`: expand the "Admin support access is explicit and scoped" line into a short Support access paragraph next to the Live demo one
  - this plan saved as `planning/admin-support-access-2026-12.md`

## Verification

1. **Server tests** (`pytest tests/integration/test_support_access.py tests/integration/test_admin_api.py tests/integration/test_demo_access.py`):
   - URL-map classification is complete;
   - a non-admin can't create or use a session, and another admin's session id is refused;
   - expired or ended sessions get 401 with `support_session_expired`;
   - read-only refuses writes, apart from the analytics POST;
   - `goal-levels?root_id=` returns the target's effective levels, so icons match the timeline;
   - `goals/<id>/metrics`, the fractal list and feature flags run as the target;
   - denied endpoints (auth/me, storage, agent, admin) return 403;
   - one audit row per session start, one per write, none per read;
   - read-write writes produce `event_logs.support_session_id`, and the owner's timeline and logs show `changed_by_support` without the admin's id;
   - the heatmap regression test.
2. **Client unit tests:**
   - `supportSession.test.js`: header injection, the read-only guard, admin/auth exclusions, sessionStorage failure tolerance;
   - `OutboxContext` disabled during a session;
   - `useCanEdit`;
   - the banner renders on every route.
3. **E2E** (rebuild the client first, since e2e serves the built `dist`): new `client/e2e/admin-support.spec.js`. Using the showcase seed admin plus a second user:
   - open read-only;
   - navigate Goals → Sessions → Templates → Programs → Logs with the banner present and no errors;
   - tree icons equal timeline icons;
   - no "+ Add" controls show;
   - IndexedDB holds no records for the admin's user id;
   - Exit returns to `/admin` with your own data;
   - read-write: create a goal, and the owner's timeline shows "Changed by support".
4. **Manual:** repeat your friend's-account walkthrough from the screenshots and confirm templates load and icons agree.
5. `npm run lint`, the maintainability audit, and the full `pytest` suite.

## Implementation notes (2026-12-16)

- An ended, expired or no-longer-admin session answers **403** `support_session_ended`, not 401 as planned:
  a 401 would send the client into its token-refresh path for what is a support-session problem.
- Denied routes answer 403 `support_not_available`; read-only writes 403 `support_read_only`.
- Support routes live in `blueprints/admin_support_api.py`, registered on the admin blueprint (keeps
  `admin_api.py` under the 800-line gate and reuses its single database boundary).
- `event_logs.support_session_id` is hidden from analytics (structured and raw SQL) by
  `UNQUERYABLE_COLUMNS` in `services/_analytics_catalog.py`; excluded from demo snapshots and device sync.
- The session payload carries the viewed account's display preferences (`flowtree_views`, completed-goal
  colours), since the client reads those from the signed-in user.
- Outbox requests are marked `_ownAccount` so an admin's own queued write never picks up the header.
- Calendar error ("Timeline calendar could not be loaded"): not reproducible locally for fresh goals as
  owner or admin; needs the production log line for `GET …/activity-heatmap` on the affected goal.
- iPhone: the owner-facing "Changed by support" marker on the goal timeline is recorded as web state debt
  (`apple/parity-backlog.json`); the native timeline should show it once the API field is consumed there.
