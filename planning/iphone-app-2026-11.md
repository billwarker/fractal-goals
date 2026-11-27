# Stage 2: the iPhone app for practice (Phase I-core)

## Context

Stages 1 (sync) and 3 (Mac app, unsigned) are built and green in CI. The audit of them is now in
`planning/native-apple-apps-2026-11.md`. Stage 2 is a native SwiftUI iPhone app whose rule is **parity
with mobile web**:

- Each native screen has the same features as the mobile-web screen it replaces, and the same
  concepts and modes. Nothing is reinvented for the phone.
- Nothing is added that mobile web lacks. Reminders, Live Activity, widgets and Siri intents are out
  of scope for now.
- Screens not yet native open the mobile web build inside the app. The app syncs with web and Mac through the existing feed (`/api/sync/snapshot`,
`/api/sync/changes`) and replays the same REST writes with `Idempotency-Key` that the web outbox sends.

**What this machine can do:**

- It has the Swift 6.1 command-line tools and no Xcode. SwiftPM builds and runs Swift Testing here: a
  probe passed. So every Swift package (API client, domain rules, sync engine, screen logic) can be
  built and tested locally, including against `scripts/browser_test_server.py`.
- Compiling for iOS (the app and its simulator tests) needs Xcode. GitHub's `macos-15`
  runners have Xcode, so CI builds and tests the app on a simulator.
- TestFlight, push notifications, app links and signing need the Apple Developer account.

**What changes from the original Phase I design, and why:**

- **Goals keep mobile web's two modes.** Hierarchy mode (`components/goals/GoalHierarchyList.jsx`) is
  the default on phones, as `FractalGoals.jsx:103` sets it. Tree mode is ported from `FlowTree.jsx` and
  `flowTreeLayout.js`, with the geometry pinned by a node-position fixture. The view settings stay in
  the same saved surface layout (`components/surface/`), so a choice made on the web carries over.
- **In the web view, the app owns the sign-in.** The page asks the app for an access token through the
  same shell seam the Mac uses (`__FRACTAL_SHELL__`); it never holds a refresh token. That means one
  device, one token chain, and no new one-time-code endpoint. Two renewers on the same chain would
  look like a stolen token and sign the phone out.
- **The web view serves the bundled `client/dist`**, as the Mac does, rather than loading
  my.fractalgoals.com. It works offline and always matches the app's build.
- **The mirror stores records as the feed sends them.** One row per entity holds the serializer's JSON,
  plus indexed columns (type, root, parent, dates) for lists. The feed is already per entity, so
  there's nothing to normalise, and a new field needs no migration.

---

## Grade: the codebase today, measured against this plan

| Area | Grade | Why |
|---|---|---|
| Server readiness for a native client | **A-** | Device tokens with rotation (`services/device_auth_service.py`), a feed with snapshot/changes/cursor, client ids on creates, `@idempotent` writes, a version gate. Minus: `_load_goal` in `services/sync_feed_service.py` loads the whole fractal for every page that contains a goal, which the iPhone's first sync hits |
| API contract for Swift codegen | **B** | 260 paths; 191 schemas; the sync payloads (`GoalChange`, `SessionChange`, …) and app reads are typed and validated. Never fed to a Swift generator, so its 3.1 constructs are untested there |
| Domain rules ready to port | **A-** | 14 shared fixtures in `tests/fixtures/` (circuit ids, tag names, note categories, media types, deadlines, reviews, theme schedule, …) |
| Web fallback readiness | **B+** | The shell seam and capability set are proven on the Mac (`client/src/platform/`). Missing: an app-owned session mode in `platform/nativeSession.js`, and a CORS origin for the iPhone's scheme |
| Native iPhone code | **F** | None |
| Toolchain and CI | **C** | SwiftPM and Swift Testing work locally; no iOS SDK here; no Apple CI workflow |
| Design tokens for native | **C** | 261 CSS custom properties in `client/src/design-tokens.css`, several defined by `color-mix()`; nothing exports them |
| Evidence for stage 4 | **D** | No `web_fallback_opened` event, no platform or build on product events |

**Overall: C+.** The server is ready; the client doesn't exist yet. The work is the Swift side, plus four
small changes to the server and web client.

---

## S+ plan

### Step 0: audit fixes the iPhone depends on (about 2 days)

1. **Feed goal loading.** `_load_goal` loads only the requested goals, plus what
   `serialize_goal(include_children=False)` needs (child ids, last review dates), instead of
   `load_fractal_goals_for_serialization` per root.
   - Test: a snapshot of a 500-goal fractal runs a bounded number of queries per page.
   - The existing replay-equals-fresh-read test must still pass.
2. **Byte-bounded pages.** `changes` and `snapshot` stop adding entities once a page passes about
   2 MB, always including at least one.
3. **Telemetry.**
   - `platform` and `app_build` go on every product event, read from `X-Client-Platform` and
     `X-Client-Build` in `services/web_telemetry_service.py`.
   - `page_view` gains a `viewport` enum (phone, tablet, desktop). Admin → Usage can then rank pages by
     how often they're opened on phones, which sets the order of the native desk screens in Step 3.
   - New events in `services/tracking_plan.json` and privacy.md §2.3: `web_fallback_opened` (screen
     enum), `sync_conflict_recorded`, and `sync_pull` (lag and page count, sampled).
4. **ADRs.**
   - `docs/architecture/ADR_0005_DEVICE_SYNC.md` records the protocol as built: the xid log, the
     cursor and horizon, merging, write replay, the epoch reset, polling.
   - `ADR_0006_NATIVE_CLIENTS.md` records the platform seam, capabilities, the app-owned session, the
     bundled web view and version skew.
5. **Mac shell.** `lock().unwrap()` becomes poison-tolerant (13 sites in `desktop/src/`), so one panic
   doesn't fail every later command.

### Step 1: foundations in `apple/` (I1, about 3–4 weeks AI-assisted)

```
apple/
  FractalKit/                 # one SwiftPM package, iOS 18 + macOS 15, Swift 6 strict concurrency
    Sources/FractalAPI/       # swift-openapi-generator output, committed; filtered to the paths the app uses
    Sources/FractalDomain/    # ported pure rules
    Sources/FractalSync/      # mirror, puller, op log, auth
    Sources/FractalDesign/    # colours and type generated from design-tokens.css
    Sources/FractalFeatures/  # @Observable screen models, no SwiftUI (tested on macOS)
    Sources/FractalUI/        # SwiftUI views (compile for macOS here; iOS-only pieces behind #if os(iOS))
    Tests/…                   # Swift Testing
  App/project.yml             # XcodeGen: the app target only (no extensions while extras are out of scope)
  App/Sources/…               # app entry, background refresh, the embedded web view host
  scripts/generate-api.sh     # regenerates FractalAPI from docs/api/openapi.json
  PARITY.md                   # every route and sweep surface → native or web fallback
```

1. **FractalAPI.**
   - Generated by `apple/scripts/generate-api.sh` and committed, so Xcode needs no build plugin.
   - A filter config keeps only the operations the app calls.
   - CI fails if the committed output is stale against `docs/api/openapi.json`.
   - The transport is `URLSession`. It adds `X-Client-Platform: ios` and `X-Client-Build`, plus bearer
     auth from FractalSync.
2. **FractalDomain.** Each rule is ported and tested over its existing fixture, read from
   `tests/fixtures/` by path. Ports: circuit ids, tag-name normalisation, note categories, media types,
   goal deadline rules, goal review schedule, theme schedule.
3. **FractalDesign.**
   - `client/scripts/export-design-tokens.mjs` resolves the light and dark tokens, `color-mix()`
     included, into `apple/FractalKit/Sources/FractalDesign/Tokens.json` with a generated Swift
     accessor.
   - The existing contrast check runs over the export.
4. **FractalSync.** This is the part that can lose data, so it gets the most tests.
   - **Auth.**
     - The refresh token lives in the Keychain; a single-flight `actor` renews it.
     - A 401 renews once. A refresh answered with 401 signs out and wipes this user's mirror.
     - A 426 from the version gate shows "Update required" and keeps the op log.
   - **Mirror (GRDB).**
     - One database per user, in Application Support, with file protection
       `completeUntilFirstUserAuthentication` so a background refresh can read it.
     - Tables:
       - `records(type, id, root_id, parent_id, sort_key, data)`
       - `local(type, id, data)`: an overlay of pending local versions
       - `meta(epoch, cursor, user_id, synced_at)`
     - Views observe `records` with `local` laid over it.
   - **Puller.**
     - Snapshot pages go into a fresh database file, swapped in only when complete, with progress
       shown. After that it reads `changes` from the cursor.
     - It polls every 15 s while visible, pulls on launch, foreground and reconnect, and runs on
       `BGAppRefreshTask`.
     - A 410 or an epoch change starts a re-snapshot; the op log survives it.
   - **Op log.** A Swift port of the outbox's rules (`client/src/offline/outbox.js`), stored in the
     same database:
     - The op row and its overlay are written in one transaction ("shown means saved").
     - Ops are ordered per scope.
     - An op waits for any op that creates an id it mentions.
     - The same `Idempotency-Key` is used on every retry, and the body is fixed at the first attempt.
     - A connection or server failure holds every op; a failure of one op holds only its scope.
     - A 4xx is rejected but kept visible until it is reviewed.
     - Edits carry `base`, `base_sets` and `base_metrics` exactly as the web sends them.
     - When an op is acknowledged and the feed has caught up past it, its overlay is cleared.
   - **Shared conformance.**
     - New `tests/fixtures/outbox_failure_cases.json` (status, code and network error → verdict),
       consumed by the JS `classifyFailure` test and the Swift port.
     - The Swift integration suite runs `tests/fixtures/sync_merge_cases.json` and a two-engine
       convergence scenario against `browser_test_server.py`. Each engine has a gate that can take it
       offline. The scenario logs sets offline on A, edits a goal on both, then reconnects; both
       mirrors must equal a fresh snapshot.
     - A seeded chaos run reorders, drops and duplicates deliveries.
5. **CI (`.github/workflows/apple-ci.yml`, macos-15).**
   - `swift test` for FractalKit, against a Postgres started with Homebrew and the test server.
   - The API freshness check.
   - `xcodegen` and `xcodebuild build test` on an iPhone 16 simulator.
   - A PARITY check: every route in `FractalRoutes.jsx` and every entry in
     `client/e2e/sweep/manifest.js` must be classified.

### Step 2: practice screens, native at parity (about 6–8 weeks). First TestFlight build

**How parity is held, for every screen in Steps 2 and 3:**

- Each native screen is built from its React source and mobile layout, not from a description.
- `apple/PARITY.md` lists every feature of the mobile-web screen as a row (actions, modes, empty and
  error states, offline behaviour) with its native counterpart. A screen is "native" only when every
  row is ticked.
- A Swift XCUITest journey follows the same steps as the screen's Playwright mobile spec, against
  `browser_test_server.py`.
- The visual sweep's mobile captures (`client/e2e/sweep/manifest.js`) are the reference for snapshot
  tests on iPhone SE and Pro Max, in light and dark.
- A screen not yet native opens the embedded mobile web (below), so the app is complete from the first
  build.

Built in this order:

1. **The embedded mobile web.** It comes first, so every unbuilt screen works.
   - A `WKWebView` with a `WKURLSchemeHandler` serving the bundled `client/dist` at `app://localhost`.
   - The app injects `__FRACTAL_SHELL__` with `platform: 'ios'`, no `secret_*`, and a `session_token`
     command. `platform/nativeSession.js` uses `session_token` when the shell owns the session.
   - `app://localhost` is added to `CORS_ORIGINS` (`cloudbuild.yaml` plus the deploy-gate test).
   - A native back control returns to native screens. Opening it emits `web_fallback_opened`.
   - The page's edits reach the native mirror through the feed.
2. **Sign-in and Selection.** Sign in, sign up, invite, forgot and reset password, and the fractal
   Selection page, with the same fields and errors as `pages/Selection.jsx`. The first sync shows
   progress.
3. **Navigation.** Fractal switching, the same sections in the same order, and the active-session
   header from `components/layout/NavigationHeader.jsx` (mobile branch).
4. **Goals.**
   - Hierarchy mode (`GoalHierarchyList.jsx`, `useGoalHierarchyConnectors.js`) and tree mode
     (`FlowTree.jsx`, `flowTreeLayout.js`, pinned by a node-position fixture), with the same filters
     (`goalHierarchyFilters.js`) and saved surface settings.
   - Goal Detail (`components/goalDetail/`): every section mobile web shows, its edits and completion.
     Name, description and deadline use the merge fields. Completion is online-only, as on the web.
5. **Sessions, Create Session, Session Detail.**
   - The sessions list (`pages/Sessions.jsx`).
   - Create Session in its mobile layout: template, program day and quick session
     (`CreateSession.jsx`, `components/createSession/`).
   - Session Detail (`components/sessionDetail/`, `components/circuits/`): activities, metrics, sets,
     timers, pause and resume, circuits, tags, the progress chart (Swift Charts), notes and completion.
   - Every write is the same op kind and body as `client/src/offline/sessionOps.js` /
     `sessionOpHandlers.js` / `circuitOps.js`, so the server sees one client.
6. **Notes** (`pages/Notes.jsx`, `components/notes/`): the feed, filters, create, edit, delete, and
   attachments (viewed online; thumbnails cached).

### Step 2, revised (2026-11-26): rebuild each screen until it looks like mobile web

**What happened.** The first native Goals, Sessions and Notes screens carried the web's data and rules,
but their layout was invented: system font, iOS text styles, a home-made header, cards where the web
has a timeline or an expanded session. Nothing compared them with the web, because the sweep captures
were never used as a reference. The rule is parity with mobile web in **look** as well as features. So
from here each screen is rebuilt from its React component and CSS, and checked against the web side by
side.

**Already done (the shared layer, 2026-11-26):**

- `apple/scripts/parity-capture.sh` captures mobile web (Playwright, 390×844) and the app (iPhone 16e
  simulator, 390×844) on the same seeded sweep account. `ParityCaptureTests` is the app's half.
- DM Sans is bundled (OFL) and `Metric.font` draws the web's pixel sizes in it, still scaling with
  Dynamic Type.
- The grid-paper page (`GridPaper`), and the mobile header (`AppHeader` + `HeaderModel`): the fractal
  switcher, the session action with the server's active-session rule, underlined sections, Settings and
  Exit.
- Each screen in `apple/PARITY.md` has a **"Looks like mobile web"** row. A screen can't be marked
  native until it is ticked.

**The loop, for every screen (expect a few passes each):**

1. Read the screen's React component and CSS. Measure anything unclear in the browser at phone width
   (computed font, size, colour, padding), as the header was.
2. Port the layout into SwiftUI with the same structure, tokens and sizes. Port any rule it needs, with
   the logic in `FractalFeatures` (tested) and shared fixtures where the web has one.
3. Run `parity-capture.sh`, compare side by side (light, then dark), and fix the differences.
4. Tick the screen's PARITY rows, including "Looks like mobile web". Then you review it in the simulator.
   Your notes are the next pass.

**Order and known gaps:**

| # | Screen | Web source | Gaps today |
|---|---|---|---|
| 1 | Goals: hierarchy | `FlowTree.jsx`, `flowTree/FlowTreeNode.jsx`, `flowTreeLayout.js`, `flowTreeViewport.js`, `flowTreeGraphUtils.js`, `FlowTreeOptionsPane.jsx`, `FlowTree.module.css`, `pages/FractalGoals.css` | Fit-to-screen canvas with pinch and pan (`getHierarchyViewport`, `fitViewportToDrawn`). Step connectors from each icon's left. Blue active-lineage and completed edge colours (port `useFlowTreeMetrics` activity evidence over a shared fixture). The "HIERARCHY VIEW" bar with mode toggles and options. "+ Add Child Goal" links. Node text at the web's 12 px / 750 weight, 2-line clamp, 10 px meta |
|   | ↳ pass 1 (2026-11-26) | | **Done:** fit-to-screen canvas with pinch and pan, step connectors (pinned to the web's paths), active-lineage colours from the server's evidence (cached offline), node layout, options bar, add-child links. Matches in light, dark and on a Pro Max. **Left:** Tree and "+" open the web; add-child opens the goal on the web; ♭ falls back to a system glyph (DM Sans lacks it) |
| 2 | Goals: tree mode and view options | same, `getLayoutedElements` (dagre) | Tree layout pinned by a node-position fixture exported from the JS. Hide completed, hide or fade inactive. Saved surface settings |
|   | ↳ pass 1 (2026-11-26) | | **Done:** tree mode, with dagre's ranking, ordering and Brandes–Köpf positioning ported (`TreeLayout`) and matched to 14 layouts exported by `client/scripts/export-flow-tree-layout.mjs`; the mode toggle, kept per device. **Left:** the view options pane and saved surfaces |
| 3 | Goal Detail | `components/goalDetail/` | Native sheet as mobile web shows it; edits with merge fields; completion online |
|   | ↳ pass 1 (2026-11-27) | | **Done:** the panel, header, tabs, Details and Notes tabs, the goal-note composer, Edit (name, description, due date). **Next passes:** the Timeline tab (heatmap, evidence feed), the Activities tab (associator), Options (complete online, pause, sequence, review, delete), "+ Add …", charts and condition progress |
| 4 | Sessions | `pages/Sessions.jsx` and its components | Manage Templates and Manage Activities buttons. Every session as its full card: metadata grid, sections, activities with sets and totals. The Show Filters footer and query pane. Heatmap |
|   | ↳ pass 1 (2026-11-26, taken before 2 and 3: the screen people open most) | | **Done:** the Manage row, every session's full card (`SessionCardExpanded`, `SessionSectionGrid`, `ActivityCard`, `CircuitWorkSummaryCard`) with the aggregations ported and tested, ten at a time with Load More, delete with the web's confirmation, the Show Filters footer. Matches in light at 390 and dark at 440. **Left:** the query pane and heatmap (Show Filters opens the web's page); the session, goal and template links open the web |
| 5 | Notes | `pages/Notes.jsx`, `components/notes/` | The timeline: dated rail, context icons, breadcrumb context lines, "…" menu. The Show Filters footer and sheet |
|   | ↳ pass 1 (2026-11-26) | | **Done:** the timeline's rail, day nodes, session brackets, goal, activity and program nodes; `NoteCard` in its timeline form with headings, kinds, pins, context lines and markdown; "···" edit, delete and pin to next time; the server's display context worked out from the phone's copy. Matches in light at 390 and dark at 440. **Left:** the filter sheet; attachments; goal and review links open the web |
| 6 | Selection and Sign in | `pages/Selection.jsx`, `AuthModal` | Small: uppercase tracking on labels, outlined square buttons, card weights |
| 7 | Create Session, Session Detail | as Step 2 items 5 above | Built new, with the same loop from the start |

**Responsive, as the web is** (2026-11-26): the app follows the web's CSS breakpoints through `Viewport`
(`FractalDesign/Viewport.swift`): `@media (max-width: N)` → `viewport.atMost(N)`, `vw` → `viewport.vw()`,
`clamp()` → `Viewport.clamp`. Above 768 pt (iPad, a Pro Max in landscape) the web switches to its desktop
layouts, and each screen's wide layout is ported in its own pass. Captures run at 390 (iPhone 16e) and 440
(Pro Max) at least: `PARITY_DEVICE`, `PARITY_WIDTH`/`PARITY_HEIGHT` and `PARITY_THEME=dark`.

**App-wide gap:** the web takes light or dark from the account's appearance setting (light, dark, system
or scheduled; `ThemeSchedule` is ported); the app follows only the phone's. It should follow the setting.

Then Step 3's desk screens, with the same loop.

**What "done" means for Stage 2:** every practice screen's PARITY rows are ticked (features and look), in
light and dark, on the iPhone 16e and a Pro Max. The XCUITest journeys pass in CI. Then the first
TestFlight build, once the Apple Developer account exists.

### Step 3: desk screens, native in order of phone use (about 10–14 weeks in total)

The order comes from Step 0's `page_view` by `viewport` and from `web_fallback_opened`. It is set once
TestFlight has a few weeks of use. The default order, if the data is thin:

1. Programs (`ProgramCalendarPage.jsx`, `components/programs/`)
2. Settings, every section (`components/settings/`)
3. Activities (`ManageActivities.jsx` and the builders)
4. Templates (`CreateSessionTemplate.jsx`, `components/prescriptions/`)
5. Analytics (`components/analytics/`, about 12k lines; Swift Charts; the SQL console behind its flag)

Each one needs its reads typed in `docs/api/openapi.json` first (about 100 routes in all), with
response validation in the integration suite, as the practice reads have. Admin, Logs and the SQL
console's admin views stay embedded.

**Cost going forward:** every feature is then built in React and SwiftUI. The PARITY gate fails CI when
a web screen gains a feature row its native screen lacks, so the two can't drift apart unnoticed.

### Needs the Apple Developer account (not in this round)

- Signing, TestFlight, app links (`APPLE_APP_ID` turns on the association file), and the Mac's
  notarization and updater.

---

## Critical files

- **Server:** `services/sync_feed_service.py`, `services/web_telemetry_service.py`,
  `services/tracking_plan.json`, privacy.md, `cloudbuild.yaml`, `tests/integration/test_sync_feed_api.py`,
  `tests/integration/test_deploy_gates.py`
- **Web client:** `client/src/platform/nativeSession.js`, `client/src/platform/index.js` (shell
  typedef), `client/src/offline/outboxTransport.js` (fixture-driven test), and a new
  `client/scripts/export-design-tokens.mjs`
- **Mac:** `desktop/src/*.rs` (poison-tolerant locks)
- **Docs:** `docs/architecture/ADR_0005_DEVICE_SYNC.md`, `ADR_0006_NATIVE_CLIENTS.md`, `index.md`,
  `planning/native-apple-apps-2026-11.md`
- **Parity references:** `client/src/pages/*.jsx` and their `components/` folders, the mobile
  Playwright specs in `client/e2e/`, and `client/e2e/sweep/manifest.js`
- **New:** `apple/` as above, `tests/fixtures/outbox_failure_cases.json`,
  `.github/workflows/apple-ci.yml`
- **Reused:** the feed and merge services; device auth endpoints; `@idempotent`
  (`blueprints/idempotency.py`); the op kinds and bodies in `client/src/offline/`; the shell seam in
  `client/src/platform/`; `scripts/browser_test_server.py`; the fixtures in `tests/fixtures/`

## Verification

- **Here, per change:**
  - `./run-tests.sh backend` for the feed, telemetry and CORS gates.
  - `./run-tests.sh frontend` and `browser` for the shell-owned session in `e2e/native-shell.spec.js`.
    Rebuild `client/dist` first.
  - `cargo test` in `desktop/`.
- **Here, Swift:**
  - `swift build` and `swift test` in `apple/FractalKit` cover the domain fixtures, the op log rules,
    the mirror, and the integration and two-engine suites against the local test server.
  - The SwiftUI views compile for macOS.
  - For each native screen, its PARITY rows are all ticked and its XCUITest journey mirrors the
    Playwright mobile spec.
- **CI (after you push):** `apple-ci.yml` builds the app and runs the simulator tests. This is the
  first time the iOS targets are compiled.
- **On a phone (needs Xcode, then the account):**
  1. Sign in and create a session offline. Log sets, reconnect, and check the session appears on the
     web within 15 s.
  2. Edit a goal's description on the web and the phone while the phone is offline. Check the newer
     one wins and Settings → Sync offers the other.
  3. Open a screen that is still embedded. Check it is signed in, then edit there and see the change
     natively after the next pull.
  4. Revoke the phone from the web's Settings → Account. Check the phone signs out and its mirror is
     gone.

## This round of work

- **Done:** Steps 0 and 1. The embedded mobile web, sign-in, Selection, and the first native Goals,
  Sessions and Notes. The app builds and its sign-in journey passes on the iOS simulator with Xcode 26.3.
  The shared look (DM Sans, grid paper, mobile header) now matches the web.
- **Next:** the revised Step 2 loop, one screen per iteration, each reviewed in the simulator before the
  next. Done so far: Goals hierarchy, Sessions and Notes (pass 1 each). The Sessions filter pane is done (pass 1: heatmap, ranges, duration, sort, activity and goal pickers, the
  server's query rules ported and tested), and so is the Notes filter sheet (search, saved filters, categories,
  pickers, heatmap). Text fields follow the web's 16 pt phone rule. Then
  Goals tree mode (a port of dagre's layout, pinned by a fixture), Goal Detail.
