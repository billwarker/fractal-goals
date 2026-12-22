# Fractal Goals — Codebase Index

> High-level architectural map. Update this file only when ownership, core workflows,
> invariants, or quality tooling change. Put feature history and delivery detail in `planning/`.

## Product and runtime

Fractal Goals is a full-stack goal and practice tracker built around a five-level hierarchical
goal model. Sessions capture execution; activities, templates, programs, completion conditions, progress,
notes, and analytics provide structure and evidence.

- Backend: Flask on port 8001, PostgreSQL, SQLAlchemy, Alembic
- Frontend: React/Vite on port 5173, TanStack Query, CSS modules
- Liveness: `/health` and `/api/healthz`; database readiness: `/api/readyz`
- Direct local `python app.py` startup applies pending migrations; imports and WSGI discovery do not

## Architecture

### Backend

The normal flow is:

`request → blueprint → validation → service → serializer → response`

- `blueprints/` owns HTTP/auth/response concerns and stays thin.
- `validators/` owns request schemas and validation decorators by domain.
- `services/` owns business rules, tenant checks, transactions, domain events, and read models.
- `models/` owns relational shape and ORM relationships.
- `migrations/` is append-only Alembic history.

Services are the canonical mutation boundary. Ownership is rooted in user-owned fractals;
soft-deleted rows do not contribute to current state. Domain events emit only after successful
commit or through an explicit pending-event queue.

Key decisions:

- [PostgreSQL-first persistence](docs/architecture/ADR_0001_POSTGRES_FIRST.md)
- [React Query as the client data layer](docs/architecture/ADR_0002_REACT_QUERY_CANONICAL_DATA_LAYER.md)
- [Analytics service ownership](docs/architecture/ADR_0003_ANALYTICS_SERVICE_TOPOLOGY.md)
- [Device-first writes for open sessions](docs/architecture/ADR_0004_OFFLINE_SESSION_OUTBOX.md)
- [Database migration policy](docs/architecture/MIGRATION_POLICY.md)
- [Backup and restore runbook](docs/architecture/BACKUP_RESTORE_RUNBOOK.md)

### Frontend

The normal flow is:

`page/component → query or mutation hook → shared query key → API module`

- `client/src/pages/` owns route composition.
- `client/src/components/` owns reusable UI and feature views.
- `client/src/hooks/` owns server-state orchestration and invalidation.
- `client/src/contexts/` owns auth, theme, header, and lightweight UI coordination.

Theme: `design-tokens.css` holds every colour with a dark (`:root`) and light (`[data-theme="light"]`,
WinClassic-based) value; `npm run check:contrast` gates both and the maintainability audit caps raw colour
literals. The preference (System / Light / Dark / Scheduled) resolves through `utils/themeSchedule.js`,
mirrored before first paint by `public/boot/shell.js` (shared fixture `tests/fixtures/theme_schedule_cases.json`),
lives per device in `theme-preference` and syncs to `user.preferences.appearance`. User-chosen goal colours
are stored once and adapted for the light theme by `utils/themeColors.js` inside `GoalLevelsContext`.

Brand: the logo is the twelve-point star in red on black, defined once in `brand/logoGeometry.js`.
`atoms/BrandMark` draws it in the app (Landing header), and `npm run brand:assets` writes the favicon,
apple-touch, PWA and OAuth-console icons from it into `public/` (committed). `index.html`'s boot shell
and `scripts/og-cover.svg` repeat the shapes; `brand/__tests__/brandAssets.test.js` keeps them all equal.
Static files are cached as immutable, so a changed icon needs a new `?v=` in `index.html` and the manifest.

Loading: every loading state is `components/common/LoadingState`, always the spinner (variants `page` /
`section` / `inline`, `error` + `onRetry`). It stays invisible for 200 ms, then shows; after 4 s it
says "Still loading…", or that the server may be waking up while `offline/serverWarmth.js` sees reads
waiting over 2.5 s (a Cloud Run cold start or a slow network). Suspense routes use `RouteFallback`. On
the app host, `index.html` paints a matching boot loader before the bundle (with a waking hint after
4 s from `public/boot/shell.js`) and `utils/appBootHandoff.js` removes it once React shows a loading
state or content. A timed-out request's reachability probe waits 30 s
(`COLD_START_PROBE_TIMEOUT_MS`), so a waking server isn't reported offline. The maintainability audit
rejects ad-hoc "Loading…" elements and the old `.loading-spinner` class.

First run: a signed-in user with no fractals sees the ordinary Selection page and starts with its
**New Fractal** card (`GoalModal`); there is no separate welcome flow. Selection's profile row has
Settings beside Logout (`AppRouter` passes the same opener the navigation header uses). The Getting
Started checklist (`onboarding_v1` flag) orders its steps explore → activity → session → SMART →
program, has "Show me" links, sits above the phone footer and celebrates once when complete.
`client/e2e/onboarding.spec.js` drives the first fractal with the fixture's `new_user_<project>` accounts.

Landing (`pages/Landing.jsx`, copy in `content/landing.md`): one hero whose call to action is the live
demo. Each published demo (Admin → Live demo) is an icon linking to `/demo/<snapshot root>/goals?tour=1`;
"or join the waitlist" opens `demo/DemoSignupModal`. From 1024px the hero is two columns: the copy and
picker on the left, and filling the rest of the window (header to footer, out to the edge, no panel) the pointed-at example's goal tree (`components/landing/
LandingTreePreview.jsx`, lazy, so phones never load React Flow; plan `planning/landing-tree-preview-2026-11.md`).
It is the app's `FlowTree` inside a `GoalLevelsProvider` seeded with the example's published levels: visitors
can pan and zoom, clicking a goal opens the demo on it (`/demo/<root>/goals?goal=<id>`, `hooks/useGoalDeepLink.js`),
and the picker icons start the tour. Its frame snaps to the page's 20px grid, and a faint outline on those
grid lines shows while the pointer is over it. Picker icons resolve through the same seeded levels (`LandingExampleIcon`), so they match the
tree. `utils/landingPrefetch.js` accepts a static or preloaded manifest only at the current schema
(`LANDING_SCHEMA_VERSION`), so a file from an older publish falls back to the API. `index.html`'s boot copy mirrors the hero (an
architecture test ties its words to landing.md). `main.jsx` keeps its three root imports (public landing,
demo, app) as separate statements, so each root preloads its own CSS.

Live demo (`src/demo/`, plans `planning/landing-live-demo-2026-11.md` and
`planning/demo-snapshots-2026-11.md`): the real app, read-only, on frozen copies. Publishing (Admin → Live
demo, `services/landing_publish_service.py`) copies each chosen admin fractal into the demo account
(`role='demo'`, nobody can sign in; `services/demo_account_service.py`) with
`services/demo_snapshot_service.py`: a metadata-driven copy of every row the fractal reaches, ids derived
from the source's (uuid5, so demo links survive a republish), references remapped (JSON included), the
fractal's effective goal levels copied as its own, database insert-trigger effects undone, media and agent
state left out. Every reachable table must be in `COPY_TABLES` or `EXCLUDED_TABLES`; adding a table that
reaches a fractal fails `tests/integration/test_demo_snapshots.py` until it is classified there, and the
same file checks every allow-listed page reads the same on the copy as on the source. The public manifest
(`landing_example_cache`, schema 15) carries only label, root name, icon, the tour's deep links, the
owner's completed-goal colours and a `preview`: the snapshot's effective levels and its goal tree as
`serialize_goal` builds it, cut to the allowlists in `services/_landing_common.py`
(`LANDING_PREVIEW_GOAL_FIELDS`, `_ATTRIBUTES`, `_LEVEL_FIELDS`); the snapshot test fails if any other field
is published. Server boundary: `POST /api/public/demo-session` issues a 2-hour JWT with its own
audience (`services/demo_access_service.py`); `token_required` hands demo tokens to
`blueprints/demo_access.py`, which serves only GET endpoints in `DEMO_READ_ENDPOINTS` on roots that are
still published, as the root's owner (the demo account), and never media, storage, account, agent, admin or log routes.
`tests/integration/test_demo_access.py` walks every protected route in the URL map. Client: `DemoRoot`
(BrowserRouter `basename="/demo"`, `DemoAuthProvider` guest, the shared `FractalRoutes` table) and
`demoMode.js`, whose axios guard refuses writes before sending and opens `DemoWritePrompt`. In demo mode
the outbox, persisted cache, service worker, theme sync, storage connections and attachments are off.
`DemoGuide` is the tour (steps in `demoTour.js`, deep-linked via the manifest's `tour`; pages carry
`data-tour` anchors for `Spotlight`). Invite holders are sent to the app host's invite link. Covered by
`client/e2e/demo.spec.js`, `landing.spec.js` and `admin-live-demo.spec.js` (snapshot ids from `e2e/demoIds.js`).
- `client/src/utils/` owns API adapters, normalization, formatting, and pure view models.

Remote records live in TanStack Query. Components do not mirror API collections into context
or local storage. Mutation success invalidates the narrow shared query-key root that owns the
affected read models. In-session writes go through the per-user outbox (`client/src/offline/`)
instead. They patch the cache, persist, and sync in
order within each session with `Idempotency-Key` and `occurred_at`, sending under a separate lock so saving never waits on
the network; the session's queries refetch once its queue drains and stays quiet. A watchdog keeps the
invariant "pending ⇒ a send is due" (store errors retry, a frozen tab's drain lock is taken over after an
unanswered ping), the server records an idempotent write's commit in the write's own transaction, and
`offline/__tests__/outbox.chaos.test.js` checks all of it under seeded random faults. Circuits created offline use deterministic UUIDv5 child IDs (`services/circuit_ids.py`,
mirrored in `offline/circuitIds.js`). A quick session being logged is not kept: leaving Create Session discards it.
See [ADR 0004](docs/architecture/ADR_0004_OFFLINE_SESSION_OUTBOX.md).

Programs, Sessions, Notes, and Analytics share `components/layout/MobilePageFooter.jsx` (a fixed,
portalled full-width footer button) and the `--mobile-page-footer-height` / `--mobile-sidebar-height`
tokens. Mobile openers leave the header; sheets sit above the footer. Page filter panes compose
`layout/ResponsiveSidePane.jsx` (inline on desktop, portalled sheet on mobile) with
`hooks/usePersistedPaneOpen.js`; `layout/BodyPortal.jsx` portals page-level modals. Detailed layout contracts:
[UI behaviour contracts](planning/ui-contracts-reference.md#mobile-page-footer-and-sidebars).

## Core domains

### Goals and completion conditions

Goals form `Ultimate → Long Term → Mid Term → Short Term → Immediate` hierarchies. Fractal
roots self-scope with `root_id == id`. Goal status, contribution evidence, pause history,
association inheritance, condition evaluation, and timeline projections are service-owned.

Primary code: `services/goal_service.py` and `_goal_*` modules, `services/goal_condition_*.py`,
`blueprints/goals_api.py`, `blueprints/goal_conditions_api.py`, `client/src/components/goals/`,
and `client/src/pages/Goals.jsx`.

Each goal completes in exactly one way (`goals.completion_condition`): an **activity threshold**
(`goal_completion_conditions` + `goal_condition_metric_rules`: single session — N sets meeting every
rule or a total yield; cumulative — a metric or yield total; consistency — N qualifying sessions,
optionally `consecutive`, where a logged miss resets the count; sets-based single-session and
consistency thresholds count "at least N sets" either as Best (each set meets every rule) or as
Average (`set_aggregate`: each rule's average across the session's counted sets); `goal_condition_tags` limits every kind
to sets carrying all chosen tags (`tag_match = 'exact'`: exactly those), instance tags included; activities without sets are one implicit set),
**children** (all child goals complete), or **manual**. Manual completion is always allowed and is
recorded as `manual_override` unless the condition is `manual`. Progress is never stored: the pure
`goal_condition_evaluator.py` runs over canonical instance evidence inside the goal's active period
(`started_at` to deadline, minus pause intervals), and `goal_condition_service.reconcile_goal`
completes or reverts goals with `completion_source == 'condition'` in the writing transaction.
After a manual uncompletion only newer evidence re-completes a goal. Rule values are
`Numeric(14,4)`. `client/src/utils/goalConditions.js` mirrors server validation and wording;
`goalConditionText.js` words it (never "sets" for set-free activities); Goal Details shows that sentence
under the description (`ConditionSentence`, the threshold builder's box in the goal's colour).
Any write that completes or reverts a goal by its condition returns `goal_changes: {completed, uncompleted}`
(`blueprints/goal_changes.py`, an `after_request` hook; never on a stored idempotent replay); the client's
axios response hook publishes it, so `GoalChangeAnnouncer` toasts it wherever the change was made, a
change synced later from the outbox included, with **Write note** for a completion. A completed goal
without a completion note shows a dismissible prompt in Goal Details; dismissing stamps
`goals.completion_note_dismissed_at`, and a later completion asks again. `CompletionConditionEditor`
(with a debounced `condition/preview` of the unsaved draft) and `CompletionConditionSummary` render it, and `ConditionProgressChart`
charts a threshold's sessions (goal details' chart, the Progress pane's Goal progress), under the
`goalCondition` query-key root.
Targets were converted by migration `e1a2c3d4f5b6` (report: `scripts/migrate_targets_to_conditions.py`)
and their tables and columns dropped by `a4b5c6d7e8f9`. The conversion's completion backfill uses
revision-local SQL evidence in `migrations/condition_backfill.py`, feeding the condition evaluator
without hydrating current ORM models. Populated historical upgrades have their own integration gate.
See [Goal conditions plan](planning/goal-conditions-hierarchy-creation-sequencing.md).

SMART's S is **Specific**: a description, or an activity threshold, whose sentence stands in as the
description (`calculate_smart_status`, mirrored in `smartHelpers.js`).
SMART's R is **Reviewed** (relevance statements were retired into goal notes by `c6d7e8f9a0b1`).
Reviewed levels (`goal_levels.uses_reviews`; Ultimate, Long and Mid Term by default) review goals on a
cadence: the goal's own (`goals.review_cadence_*`) or the level's. `services/goal_review_rules.py`
schedules the next review one cadence after the latest `goal_review` note (or the start), honouring
`review_disabled` and `review_deferred_until`, and `is_reviewed` makes R depend on it: a due review
takes R away until one is written. Goals on those levels serialize a `review` object, with review dates
batch-loaded by `load_fractal_goals_for_serialization`. Notes carry an explicit
`note_kind` (`goal_completion | goal_review`, CHECK-constrained); guided reviews keep their answers in
`review_data`. New goals start their due date at the
level's default horizon.

Goals are created from the Program calendar, Days and Session Detail hierarchies by scoping a goal
through its icon and using its "+" (`GoalHierarchyList`, `onStartSubGoalCreation`), or from the
FlowTree via `GoalDetailModal`'s 4-step sequential flow (`GoalCreateFlow`, `GoalCreateStepper`,
`useCreateGoalDraft`: Details + level, Activities via `ActivityAssociator` with optional parent-activity
filter, Completion scoped to linked activities, Sequence + sibling/child chaining) with a live
semi-transparent draft branch preview on the focused parent. Every create path inserts the server's
goal into cached trees and refetches goal read models through `utils/goalTreeCache.js` `applyCreatedGoal`.
`POST /<root>/goals` takes the goal with its `activity_ids`, `group_ids` and `sequence` in one transaction:
all of it saves or none does, and errors name the `field`. Clients choose the goal's `id` once per draft, so a
retry never makes a second goal. Form rules (`utils/goalCreateRules.js`, `FractalFeatures/Goals/GoalCreateRules.swift`)
run the shared `tests/fixtures/goal_create_*_cases.json` and `goal_smart_draft_cases.json`. Interaction details:
[UI behaviour contracts](planning/ui-contracts-reference.md#creating-goals-from-hierarchies).

Deleting a goal takes its descendants and their notes (`services/_goal_deletion.py`). Fractal roots are refused
(`root_goal_delete`): the fractal itself is deleted instead. `GET …/delete-preview` gives what would go, and each
deletion leaves a `goal_deletions` record that `POST /<root>/goal-deletions/<id>/restore` undoes within 24 hours,
bringing back exactly those rows, and the sequence if its other steps are unchanged. Retention purges the records.

Due dates are soft guidance. `services/goal_deadline_rules.py` (mirrored by
`client/src/utils/goalDeadlineRules.js`, both checked against `tests/fixtures/goal_deadline_cases.json`)
warns when a date is after the parent's, before a child's, outside the level's horizon, or outside a
program. Goal create and update responses carry `deadline_warnings`. Nothing is rejected, and children
are never rewritten. Relative due text (Program calendar Goals pane and flow tree), calendar badges and drag-to-set:
[UI behaviour contracts](planning/ui-contracts-reference.md#goal-due-dates-on-the-program-calendar).

Sequences (`services/goal_sequence_service.py`, `blueprints/goal_sequences_api.py`) order same-level
siblings so each begins when the one before completes. They are built on pause: later steps hold a
pause interval with reason `sequence`. Manual, condition and child completions resume the next step
in their own transaction, recording `resumed_by_goal_id`, so un-completing re-pauses exactly that
step. Move, Convert Level and Delete take a goal out of its sequence. Details:
[UI behaviour contracts](planning/ui-contracts-reference.md#goal-sequences).

Goal Details has one Timeline section beneath the completion summary: a lifetime calendar heatmap (intensity =
completed-activity counts, user timezone, optional child scope) above cursor-paginated evidence
cards; selecting a date filters the list. Header, sticky calendar, footer and responsive sizing
contracts live in [UI behaviour contracts](planning/ui-contracts-reference.md#goal-details-and-timeline).

`blueprints/goal_history_api.py` registers history reads. `services/goal_timeline_service.py` owns the
shared evidence projection, `services/goal_activity_heatmap.py` daily aggregation, and
`services/goal_timeline_page.py` stable mode filtering/cursors. Calendar summaries use complete
evidence; pages default to 20 entries with no total-history cap, and rich activity data loads
only for the selected page. Shared activity instances count once. `components/common/CalendarHeatmap.jsx`
serves goal and session calendars; `GoalTimelineFeed.jsx` and `GoalTimelineEntries.jsx` own the list
and canonical cards. All queries share the `goalTimeline` invalidation root. Published landing
snapshots reuse the list without authenticated fetches or a heatmap.
See [Goal Timeline](planning/goal-activity-heatmap.md).

Goal evidence is resolved per activity instance: active direct instance links are unioned with
existing definition/group sources, and each instance counts once across overlapping sources and
ancestor rollups. One-off links roll upward, never inherit downward or add a definition to a
reusable activity catalog. Occurrence dates retain goal lifetime and pause/completion
exclusions. `services/instance_goal_evidence.py` owns that attribution invariant;
`activity_instance_goal_service.py` owns authenticated, reversible association mutations and
reconciles affected goal conditions in the same transaction. The additive `activity_instance_goal_associations` table preserves creation history
on soft removal/restoration and cascades hard deletion. Canonical instance serialization exposes
only direct links as `associated_goal_ids`, projected with instance reads rather than per-row queries.

One inheritance rule everywhere: `services/effective_goal_activities.py` is the reference (direct and group
links, live subgroups included, rolled up through every ancestor, plus one level of `inherit_parent_activities`),
and every SQL read that matches activities to goals through groups uses `services/goal_activity_scope_sql.py`
(a group link reaches its live subgroups) — timeline, heatmap, conditions, metrics, history and notes. The client
(`utils/effectiveGoalActivities.js`) and the iPhone (`GoalActivityLinks`) port it, all three checked against
`tests/fixtures/effective_goal_activities_cases.json`. Goal activity payloads carry `sources` and
`has_direct_link`; `?include=one_off` adds one-off-only entries for Goal Details ("Logged one-off"). Any change to
activities, groups or links invalidates every goal's read models (`invalidateGoalActivityReadModels`).

A goal links any number of live activity groups (migration `68b47064d279` dropped the one-group index;
its downgrade refuses while any goal holds several, listed by `scripts/report_multi_group_goals.py`).
Every goal↔group write goes through `set_goal_activity_groups` in `services/goal_activity_group_links.py`,
which records a history event per added or removed group; callers lock the root, and links are
independent (linking is idempotent, unlinking removes one group, the group-side goal list touches only
that group). Affected activity-threshold goals and ancestors are reconciled in the same transaction.
Goal payloads list groups in `attributes.associated_activity_group_ids` (`getGoalNodeActivityGroupIds`);
association relationships ignore removed link rows and deleted groups.
Goal↔group routes live in `blueprints/goal_activity_groups_api.py`.

Session Detail exposes reversible one-off links on actual activity instances (including circuit
members and completed sessions) through the scoped goal's icon, only when that instance is selected
and a goal is scoped. Cards always show the lowest goal on each branch the instance counts toward
(`InstanceGoalIcons`, the same resolution as the Goal Hierarchy pane); picking a one-off-only activity from
the scoped picker links the new instance to the scoped goal. While scoped, the
add-activity picker unions the goal's catalog with definitions linked one-off to the goal or a
descendant (`load_instance_linked_activities`, bounded, never the reusable catalog), and new
definitions are seeded with the scoped goal and its group. `useActivityInstanceGoalAssociation` owns
cache updates and evidence invalidation; duplication starts with no one-off links. Interaction details:
[UI behaviour contracts](planning/ui-contracts-reference.md#session-detail-one-off-goal-links) and
[Scoped goals and instance associations audit](planning/scoped-goals-instance-associations-audit.md) and
[Scoped-goal group prefill and one-off link visibility](planning/scoped-goal-group-prefill-and-instance-link-visibility.md).

### Sessions, activities, and progress

Sessions are the execution container. Each user can have one unfinished session per fractal,
including paused sessions.

Templates have one shape (sections of items; no `session_type`, migration `aa1d1082d073` turned the old
quick templates into one-section templates). A quick session has no template: it is logged on Create
Session (source "Quick Session", `?source=quick`) as a page-only draft (`hooks/useQuickSessionComposer.js`,
`utils/createSessionQuickDraft.js`), one card of activities beside the distinct recent quick
sessions (`GET …/sessions?session_type=quick`), and created already complete by `POST …/sessions/quick-complete`
in one transaction (1–20 activities matched by position, `session_data.session_type = 'quick'`). `POST
…/sessions` refuses quick sessions (`quick_session_use_complete`). Its activities are logged in the program-day
plan's components (`prescriptions/PlanItemRow`, `PrescriptionEditor` with `valueKind="logged"`,
`PlanItemPicker`); repeating a recent one shows last time's values as the inputs' placeholders.
See [Quick sessions rework](planning/quick-sessions-create-session-rework-2026-11.md). Session Detail offers duplication only for completed sessions after
the shared active-session query confirms none is ongoing. The Sessions sidebar has no completion
filter; legacy completion URL parameters do not constrain its list or heatmap.

Activity definitions and instances, metrics, sets, circuits, work intervals, templates, and tags remain relationally linked. Dynamic progress is
calculated from canonical result data; obsolete snapshot progress is not a competing source.
A tag is one `ActivityTagDefinition` per fractal, and any tag can be used on any activity: instance
links (`activity_instance_tags`), set links (`activity_set_tags`), circuit run/round scopes
(`circuit_scope_tags`, pure references) and planned tags all hold its id. Names are unique per
fractal for the tag's whole life, archived tags included, through the generated `normalized_name`
column (collapse whitespace, then trim and lowercase); `services/activity_tags.py` and
`client/src/utils/tagNames.js` mirror it against `tests/fixtures/tag_name_normalization_cases.json`.
Create and rename return 409 `tag_name_taken` with the existing tag, so pickers offer "Add" or
"Restore" and the manager offers "Merge into…" instead of ever creating a copy. Tag families
(`ActivityTagFamily`) order tags in every picker (families by `sort_order`, then "Other tags"); a
single-select family allows one of its tags directly on an instance or set (422
`tag_family_single_select`; circuit scopes replace the sibling and restore it on removal). Merge and
hard delete rewrite planned tags in stored plans (`services/tag_reference_rewrites.py`). Database
triggers keep each link inside its fractal and maintain `tag_signature` on instances and sets. All
pickers group options with `client/src/utils/tagPickerOptions.js`.
See [Tag families and tag-aware progress](planning/tag-families-and-tag-aware-progress.md).
Metric input type and precision are live settings of the shared fractal metric, including for
existing active/completed sessions and template prescriptions. Saving a metric refreshes activity
and circuit definition caches; formatting changes preserve recorded and planned numeric values.
Template session creation assembles activity-derived goal scope once after all standalone and
circuit activities are instantiated; circuits added later attach their member goals directly.

Primary code: `services/session_*`, `services/activity_*`, `services/progress_service.py`,
`services/timer_service.py`, `blueprints/sessions_api.py`, and the matching client hooks/views.

Template section items carry a stable `item_key` (never `id`, a legacy activity-id alias) and an
optional `prescription`: planned values per set or per metric, activity and set notes, and planned
tags (`tags`: catalog tag ids on the activity and on each set) (`validators/prescriptions.py`
owns shape; `services/prescriptions.py` checks that metrics and splits belong to the item's activity
and respect metric bounds, and that tags are active tags of the fractal). Planned tags are
applied to the new instance and its planned sets at session creation, like tags added in-session. Templates count content edits in
`revision`. Session creation snapshots the authoritative template's or dated plan's prescription onto
`activity_instances.prescription`, looked up by `item_key`; client-sent planned values are ignored.
Circuit items may plan rounds and per-round slot values; the run starts with the planned rounds and
snapshots the plan on `circuit_runs.prescription`.
Planned set activities start with one empty `planned` set per planned set and are reference-only
(no metric defaults). Plan editors live in `components/prescriptions/`, plan section helpers in
`services/plan_sections.py`, and the session card's "(plan …)" hint in `utils/sessionPrescription.js`.
Plans never feed completion conditions.

Timer mutations persist the timer state and derived duration statistics in one
transaction, then emit immutable event payloads after commit. Completing a session is also a
terminal timer boundary: its open ordinary activity work interval is closed in the same
transaction before the session is committed; circuit-child timing remains owned by the circuit
clock. Completing a paused session ends it at the pause boundary (`last_paused_at`), not the click:
`session_end`, paused activity timers, and paused circuit runs all close there, and any client-sent
`session_end` is ignored; `completed_at` still records the click. Timer, pause/resume, circuit
start/complete and completion writes accept `occurred_at` (the user's action time), clamped by
`services/occurred_at.py`. In-session write routes are `@idempotent` (`blueprints/idempotency.py`).
`services/timer_loading.py`
owns their response loading contract. Work-interval row locks may be reused only
inside the same SQLAlchemy transaction or savepoint.

Session Detail's "Activity" duration is live: the session's item durations plus any running activity or
circuit timer, by the one rule in `utils/sessionTime.js` (`liveInstanceSeconds`, `liveCircuitSeconds`)
that instance cards and circuit timers also use (`hooks/useLiveActivityDuration.js`). All of them tick on
one shared clock, `hooks/useSecondTicker.js`, so they change together.

Session Detail's main mobile workspace uses full-width hierarchy bands with depth-independent
insets, three-column name/value/unit rows with progress hints underneath, and one mobile
Start/Stop/Duration row; circuit names align left and selection perimeters paint above
descendant backgrounds.
The page's `data-session-detail-content` boundary scopes the shared component styles.
See [Mobile session hierarchy](planning/ui-contracts-reference.md#session-detail-mobile-hierarchy).

### Programs

Programs contain dated blocks and reusable program-day definitions. The complete domain and UI
description is in [Programs — domain and UI reference](planning/programs-domain-reference.md).
Program goal-completion totals share the Goals pane's eligibility rule: completed goals outside
inclusive program dates are excluded; unfinished goals and goals without completion dates stay
eligible, including descendants of excluded parents. Structural scope for evidence attribution
remains unchanged. Selected timeframes narrow the numerator only; the denominator remains the
program-wide eligible goal count. `services/program_goal_window.py` and
`client/src/utils/programGoalWindow.js` share regression fixtures for this contract.

`ProgramCalendarPage` owns the header Calendar/Days switcher (before Program Options) and
program date-span subtitle; `ProgramSidePane` owns scoped content and the Details/Goals
switcher beside Collapse in its header, including in the Days view.

**Ownership and scheduling.** Program days belong to the program (`program_days.program_id`), not a
block. A day recurs on weekdays (`day_of_week`) every `repeat_every_weeks` weeks (week zero is the
Monday–Sunday week containing the program start) and/or on explicit dates stored only as
`program_day_occurrence_schedules` rows. `program_day_occurrence_exclusions` suppress single dates.
Blocks only label the dates they cover (`block_for_date`) and can track weeks (`track_weeks`,
`week_start_day`); `services/program_rollups.block_weeks` and `client/src/utils/programBlockWeeks.js`
share one definition tested against `tests/fixtures/block_weeks_cases.json`. Days are managed at
`/api/<root>/programs/<program>/days[/<day>[/duplicate|/schedule|/unschedule|/move|/goals]]` and
ordered by `PUT …/days/order`. `utils/programDaySchedule.js` owns the client schedule projection.

**Calendar invariants** (every write path: UI, API, agent proposals). `services/program_calendar_invariants.py`
rejects overlapping blocks (backed by the `ex_program_blocks_no_overlap` exclusion constraint) and any
date holding more than one program day. Every calendar write takes the program row lock first.
Violations are 409 `ProgramServiceValidationError`s (`program_block_overlap`,
`program_day_date_conflict`) with a `conflicts` list; `utils/programCalendarConflicts.js` mirrors them
as editor hints. Program-day goals are bounded by the program's goals and descendants
(`services/program_focus.py`); narrowing returns 409 `program_day_goal_out_of_scope` until resent with
`prune_day_goals`. `program_block_goals` is retained legacy data.

**Evaluation.** `services/program_day_occurrences.py` is the canonical calendar evaluator (seven day
states, chain roles, per-date completion). Every caller loads candidate sessions through
`services/program_day_credits.py`, so calendar, metrics, day review, and Create Session attribute
sessions identically. Manual Complete/Rest statuses and fractal-wide calendar events
(`services/calendar_periods.py`) resolve in that evaluator: manual override, then a streak-protecting
event, then automatic evaluation. Streaks are drawn from server `chain_role`/`run_length_at_date`, never
recomputed in the client.

**Activity conditions.** A program day may also ask for activities (`program_day_activity_conditions`,
optional tags in `program_day_activity_condition_tags`, `tag_match` contains/exact), each required or
optional. One is met by any completed instance of the activity in any of the owner's sessions on the
occurrence's date (a quick session included; the session's local date, as for credits), narrowed by its
tags with the goal evaluator's `counted_sets`. `program_day_credits.load_program_activity_evidence` loads
them in one query per window. Templates and activities are one pool: every required item done, and
`completion_min_templates` (kept for API and analytics compatibility) counts both. A day may ask for
activities only; Create Session then offers "Log with a Quick Session"
(`/create-session?source=quick&activities=…`). App-only field: agent proposals don't set it.
See [Program day activities and goal completion](planning/program-day-activities-and-goal-completion-2026-11.md).

**Read models.** The client expects metrics calculation v10 (`services/program_metrics_service.py`,
`program_rollups.py`, `program_block_metrics.py`), day read model schema v8
(`ProgramDayReadModelService`, IANA timezone required, bounded window, cursor-paged detail), and the
root-scoped calendar feed schema v1 (`GET /api/<root_id>/programs/calendar-feed`,
`ProgramCalendarFeedService`, ≤62 days, weak ETag, month chunks nested under the day read-model query
root). `services/program_scope.py` resolves program scope; execution metrics are bounded server read
models, not client recomputation. The Days workspace reads one evaluator pass from
`GET …/plan-occurrences`. Program read models omit alignment metrics; day-review session rows
show timing and a credit-options menu without credit-source labels. Goal evidence still owns
coverage and streak evaluation.

**Dated session plans.** `program_session_plans` (`services/program_session_plans.py`) holds one plan per
program day, template, and date. Plans are virtual until saved (an unplanned occurrence *is* the
template), save with `row_version` (409 on conflict), never get rewritten by template edits, and are
materialized into a session's transaction when chosen in Create Session
(`sessions.program_session_plan_id`). Create Session also lists previous days and plans; a session started
from one happens today and never credits the past date.

**UI ownership.** `pages/ProgramCalendarPage.jsx` composes the Calendar and Days views;
`components/programs/` owns the calendar, side pane, blocks panel, and `ProgramOptionsModal`;
`components/programs/days/` owns the Days workspace. Within the calendar, `ProgramCalendarView` wires
FullCalendar, `programCalendarCellDecorations.js` owns imperative day-cell decoration,
`useContinuousCalendarScroll` owns month tracking/continuous scrolling, and `useCalendarDragSelection`
owns multi-day gestures; `utils/programCalendarContinuous.js` and `utils/programCalendarStreaks.js`
own continuous-mode windows and streak drawing.

**ORM note.** `ProgramDay.template_links` is the only writable path to `program_day_templates`;
`ProgramDay.templates` is `viewonly`, so ORM cascades delete each link once.

Days logged-session cards share the Session Detail query cache. `CompletedSessionHeader` owns
badge navigation and session metadata; shared prescription editors own circuit round/member
highlighting in both editable and read-only cards. See
[Plan editor UI contracts](planning/ui-contracts-reference.md#plan-editors-and-planned-value-hints).

Detailed design:

- [Programs — domain and UI reference](planning/programs-domain-reference.md)
- [Program-level days and block weeks](planning/program-level-days-and-block-weeks.md)
- [Days alignment, picker, and goals](planning/program-days-alignment-picker-goals.md)
- [Program days and dated session plans](planning/program-days-session-plans.md)
- [Program calendar and chain read model](planning/programs-scoped-sidepane-chain-calendar.md)
- [Program metrics](planning/program-metrics-insights.md)
- [Program-aware session creation](planning/program-aware-create-session.md)
- [Manual and bulk program-day statuses](planning/program-day-manual-statuses.md)
- [Day review summary and session credit](planning/program-day-review-summary-and-credit.md)
- [Calendar events and occurrence scheduling](planning/program-calendar-periods-and-scheduling.md)
- [Viewport-driven calendar feed](planning/program-calendar-viewport-feed.md)
- [Calendar invariants and optional templates](planning/program-calendar-invariants-and-optional-templates.md)

### Bounded history reads

`ProgressService` resolves predecessors for a whole batch in one SQL statement, then hydrates
only requested instances and those predecessors. An instance compares with the latest earlier
instance whose own tags match its comparison context: the same tags by default, chosen tags, or
all history (`activity_instances.progress_compare_mode` plus `activity_instance_compare_tags`),
optionally only within the same session template and/or program day
(`progress_compare_same_template` / `progress_compare_same_program_day`). It is set per instance
from the Progress pane and never changes other instances; `activity_progress_defaults` remembers the
choice per activity × template/program day, and an insert trigger pre-applies it to new instances
there. `GET …/progress-series` feeds the pane's chart: `chart_settings` (resolved by
`services/progress_chart_settings.py`) says whether it's goal progress (the in-scope goal condition,
`services/progress_chart_spec.py`), an activity trend (a metric or yield), a scatter or a metric trend,
with its metrics and set aggregation (top / average / total for yield). The choice is saved in
`activity_progress_charts` per activity × template/program day (both NULL: activity-wide, the fallback)
via `PUT …/activity-instances/<id>/progress-chart`; saved fields that no longer apply fall back to the
default (goal progress, else a scatter for 2+ tracked metrics, else a trend). Instance saves return
`progress_comparison`, and their ack writes it and the saved values to the session cache and the cached
series together (`patchProgressSeriesInstance`), so progress hints and the chart move as one. Hints show a saved value's change (▲/▼) even before completion, and the last value until one is entered. The client draws it with
the Analytics charts (`ScatterPlot`, `MetricTrendsChart`) and one set-aggregation utility,
`utils/setAggregation.js`, shared by every activity chart. Each group of sets
with the same set tags compares with the latest earlier instance in that context holding such sets,
k-th set to k-th set. Completed predecessors take priority and same-session instances are excluded.
Matching uses the trigger-maintained `tag_signature` columns (lookup keys, not stored progress).
There is no competing full-history comparison cache/calculation.

`goal_evidence_query.py` projects canonical timeline identities; `goal_evidence_read_model.py`
owns SQL keyset pages and timezone-aware daily aggregates. `GoalTimelineService` enriches
only the selected page through `GoalHistoryReadModel`. Snapshot publication retains its
request-scoped preloaded history projection.

`goal_analytics_queries.py` owns relational analytics attribution; `GoalAnalyticsService`
returns SQL aggregates by default and explicit chart buckets on demand (366 points for one
goal, 120 per goal for multi-goal charts). Date/activity filters apply before aggregation.
`SessionAnalyticsService` caps each evidence page at 500 instances within a paginated
session window and reports continuation for both instances and older sessions. Analytics charts
automatically traverse both continuations, merge session identities, and show loading/retry status
until full history is available. Activity/session charts wait for complete history before rendering;
Progress deep links start that history read alongside the activity catalog. Circuit section identities
are bulk-loaded, and predecessor lookups drive from indexed activity instances before session scope.
`SessionListReadModel` remains available through the opt-in `view=summary` API. The Sessions
page requests full session records so activities and notes render inline as each page loads,
without a separate detail-expansion control. `WindowedSessionRow` retains real cards in the DOM and uses CSS `content-visibility: auto`
to defer offscreen layout and paint. Intrinsic block sizes remember rendered heights; selected
and focused cards stay rendered. No observer-driven unmounting or placeholder buttons participate
in scrolling. Background
session refreshes retain the loaded list instead of replacing it with a loading screen.

FlowTree time split: `GET /api/<root>/goals/time-stats` (`services/goal_time_stats.py`) returns each goal's
activity seconds in a window (or all time) and its last activity, in one bounded pass with the evidence rule;
circuit members share their run's duration. The client computes each edge's share of its siblings' time
(`flowTree/flowTreeTimeStats.js`) and shows labels and edge details
([UI contracts](planning/ui-contracts-reference.md#flowtree-time-split-and-edge-details)).

`flowTreeLayout.js` owns geometry. `useFlowTreeGraph` memoizes it by ordered topology,
layout mode and viewport class, separately from callbacks, colors and evidence presentation.
Optional surface widgets and the quick-session workspace load at their use boundaries.

### Notes and analytics

Notes support goal/session/activity scoping and safe markdown media rendering. The Notes page groups
notes into four categories by where they were written (`services/note_filter_spec.py`
`CATEGORY_CONTEXT_TYPES`, mirrored in `utils/noteTypes.js` and checked against
`tests/fixtures/note_categories.json`): General, Goals, Sessions, Programs. One filter spec (quick-search words and phrases, keyword
conditions that each *contain* or *equal* a whole word/phrase combined all-or-any, categories, goals,
activities, pinned) is applied in SQL by `services/note_feed.py` for both the feed and its per-day heatmap.
"Equals" uses an escaped word-boundary match, so user text is never a pattern; there is no regex search.
Saved filters (`note_filters`, `services/note_filter_service.py`) are full specs, and every selected one is
AND-ed with the ad-hoc spec. Filter state lives in the URL (`hooks/useNotesPageFilters.js`); the side pane
holds the heatmap, search (whose right-edge button opens `FilterModal` to create or edit a filter), compact
saved-filter toggles and the remaining controls; active conditions show as badges beside the note count.
Goal and activity pickers are shared with the Sessions page through `components/common/FilterPickerModals.jsx`. `NoteTimeline` draws one rail whose node geometry comes from shared CSS variables.
The Notes page doesn't write notes. Feed pages are enriched in a fixed number of queries
(`services/note_display_context.py`: an activity note's recorded sets and plan note, goal paths,
program names), so cards never fetch per note.

`notes.context_type` is CHECK-constrained. Program-date notes (`program_date`: `program_id` plus
`calendar_date`, `services/note_program_dates.py`) belong to a date in a program, not a program day;
the day read model returns them as `detail.notes`. Notes are never pinned to the top (`pinned_at` is retired and
unread). An activity note can be pinned to the activity's next instance, a session note to the next
session (`carry_forward_at`). `services/note_carry_forward.py` owns that: a `before_flush` hook uses up
the pin (`carried_into_instance_id` / `carried_into_session_id`) when an instance of the activity, or a
session, completes in another non-quick session, in the same transaction, whichever path wrote it. `GET …/sessions/<id>/carried-notes` feeds Session Detail's `ActivityPinnedStrip`, which
also shows the plan's activity note. Guided goal reviews store `review_data`; the server derives the
note's text (`services/goal_review_content.py`). See
[Notes update](planning/notes-update-2026-11.md) and
[UI behaviour contracts](planning/ui-contracts-reference.md#notes-pins-carried-notes-and-program-dates). Analytics uses
a tenant-governed semantic catalog with structured queries and a flag-gated raw SQL path whose
parse-based relation/function allowlist, read-only savepoint, and optional least-privilege role are
described in [Analytics SQL boundary](docs/architecture/ANALYTICS_SQL_BOUNDARY.md) (default-deny
names and types, pinned `search_path`, in-database output budgets). Saved views are
separate from dashboard layout; registered visualizations provide explicit query explanations.
Goal analytics resolves explicit instance sessions through a bounded primary-key lookup;
keep that correlation to avoid quadratic joins when tenant statistics lag behind history imports.

Media has one structured attachment boundary: `models/storage.py`, `services/media_service.py`,
`services/storage_connection_service.py`, `services/storage_upload_service.py` and
`blueprints/storage_api.py`. User-owned Google Drive (`drive.file` + Picker) and Dropbox App Folder
connections retain encrypted credentials; originals stay in the provider. Pictures, video and audio
share one canonical type table (`storage_common.MEDIA_TYPES`, mirrored in `utils/cloudUpload.js`,
checked against `tests/fixtures/media_types.json`); aliases such as `audio/x-m4a` are canonicalized at
upload, provider-metadata and playback boundaries. `MediaAttachment` renders `<img>`, `<video>` (provider
poster) or `<audio>` (no poster) by kind. Notes link to scoped
media assets through `note_attachments`; goal notes/reviews/completion notes, sessions and activities reuse that
store. Goal descriptions link through `goal_attachments`, read on demand (`GET …/goals/<id>/attachments`,
`hooks/useGoalDescriptionAttachments.js`) so goal trees never load them, and saved with the goal update
(`attachments`). Media is playable, to its owner only, while attached to a live note or a live goal, or while not attached to anything yet (previews before saving). Text fields outside quick
bars use `notes/AttachableField` (paperclip menu, paste, drop, compact chips). OAuth combines single-use PKCE state with a dedicated browser-bound Lax callback cookie;
the main production auth cookie stays Strict. Shared note cards render `NoteMedia` / `MediaAttachment`. `hooks/useAttachmentDraft.js` owns a
note's draft attachments: device files, pasted and dropped pictures upload through `utils/cloudUpload.js`
with resumable chunks into the user's upload destination (`storage_connections.upload_default`, chosen in
Settings when several accounts are connected; otherwise the first connected one), and only finished uploads
reach the note payload. `NoteAttachmentsEditor` renders a draft for full composers; quick bars (goal
`SidePaneNotePanel`, session/activity/circuit `NoteQuickAdd`) use one paperclip, `notes/AttachMenuButton`,
offering this device or cloud storage. Session-side notes pass serialized attachments so outbox placeholders
render them; `useSessionNotes` sends only ids and descriptions. `CloudMediaDialog` only chooses existing files. A note's
"···" menu (`notes/NoteOptionsMenu`, body-portaled so cards keep their `content-visibility` containment;
toggling it mid-click crashed Chrome) opens attachment management, where `AttachmentFileRow` renames the
original in storage (extension fixed), removes it from the note, or moves it to the provider's trash and
drops it from every note (`MediaService.rename`/`delete_from_storage`). Connections carry an explicit
`status` (`active | reconnect_required | disconnected`); a revoked refresh grant becomes
`reconnect_required`. Settings → Cloud Storage (`components/settings/StorageConnectionsPanel.jsx`)
owns connect, reconnect and disconnect through `hooks/useStorageConnections.js`; provider OAuth returns
to `/storage/connected`, which reports an allowlisted result to open tabs and closes; a native app's returns to the
app, which finishes it signed in (`/storage/<provider>/complete`). Only `invalid_grant` ends a connection, and the
retention job keeps quiet ones alive. Session-note attachment
writes use the existing outbox; media bytes are online-only. Public landing publication strips
private attachment data, and exports omit credentials. Integrations remain unavailable without
provider configuration. Setup and real-account release gates:
[BYO media runbook](docs/architecture/BYO_MEDIA_RUNBOOK.md). Original audit and delivery evidence:
[BYO storage audit](planning/byo-storage-audit-2026-10-26.md).

Pasted Drive previews, direct HTTPS videos and Markdown image URLs remain supported by the
shared Markdown renderer; Drive resource keys survive preview normalization. `ComposeLinkPanel`
is the canonical link picker for inline and hoisted note composition.

**Goal charts** replace the old target manager's per-goal view: saved activity, goal and session
views (`analytics_dashboards`, `kind='view'`) attach to goals through `goal_analytics_views` (migration
`d7e8f9a0b1c2`; `services/goal_chart_service.py`, `blueprints/goal_charts_api.py`; at most 12 a
goal; query views stay in Analytics). Goals point to the view, so edits flow through; deleting
a view removes its links after a warning that names its goals. Activity-threshold goals also get
a derived (never stored) "Progress toward…" chart. `useVisualizationContext` is the one chart
context for `ProfileWindow`, `AnalyticsWidget` and `SavedViewChart`; small containers render the
simplified `compact` density (`applyChartDensity`, `useContainerDensity`). Embedded charts read
bounded data (`/activities/<id>/analytics-evidence`, 500 newest). UI lives in
`client/src/components/goalCharts/`. Expanded goal charts and Session Detail's expanded Progress chart
share `analytics/ExpandedChartFrame` and `ChartGoalSurface`. See [Goal charts plan](planning/goal-analytics-charts.md).
On phones (`PHONE_QUERY`: `(max-width: 768px)`, or a short touch screen held sideways) the frame covers
the screen on its own page grid with the header hidden, rotated 90° when the phone is upright, and
`pageGridSnap` puts the plot's edges on grid lines. The iPhone app mirrors it in
`FractalUI/Analytics/ExpandedChartFrame.swift`, presented full screen (`expandedChart`) by Session
Detail, the Progress pane and goal charts. It is the only iPhone screen allowed in landscape:
`OrientationLock` (answered by the app delegate) keeps every other screen portrait, and iPad turns
freely. Charts inside it snap with `gridChart`/`gridSnapped` (`FractalFeatures/Analytics/GridSnap.swift`,
ported from `pageGridSnap.js` with the same test cases). The `session.progress-expanded` recipe
captures it; its frame differs from the web's by design (the web rotates inside an upright viewport,
the app turns the screen). See [Landscape expanded charts](planning/landscape-expanded-charts-2026-12-14.md).

Goals are marked on analytics charts on the iPhone as on the web. `FractalFeatures/Goals/GoalMarkers.swift`
ports `utils/goalConditionLines.js`. Both are checked against `tests/fixtures/goal_marker_cases.json`, and
both read `GET /{root}/goals/conditions?activity_id=`. `FractalUI/Analytics/ChartGoalMarkers.swift` draws each
goal as its level's icon, and holds the shared `ExpandableChartFrame` and `CompactChartFrame` and the
compact axes (`chartDensityOptions`). The goal timeline's summary adds the time spent on activities
(`total_duration_seconds`). The goal modal's footer hides while the keyboard is up, on both platforms,
except for the Notes composer.

The iPhone keyboard is handled app-wide by `FractalUI/Primitives/KeyboardAssist.swift` (installed by
RootView). It publishes `visible`, which Session Detail uses to hide its Details/Progress dock. A tap
outside a text field ends editing. A focused field that would sit low is scrolled to 40% of the space
the keyboard leaves. Metric fields use the decimal pad with the operator rail above it
(`metricKeyboard`'s MathKeys), so they have no separate ± button. Mobile web matches this on touch
screens: `client/src/hooks/useKeyboardAssist.js` is installed by AuthenticatedRoot and does the dock,
tap-to-dismiss and field position. MathKeyBar opens under a focused number field, with no toggle.

Saved Analytics lists goal links and chart identity in a batched read (`DashboardService.list_dashboards`).
Views and dashboards can be pinned, renamed, duplicated and ordered by last opening; opening and
pinning preserve the content edit timestamp (migration `e3a5c7b9d1f2`). The saved browser renders one
compact view preview at a time through `SavedViewChart`. `AddViewToGoalsModal` shows per-goal chart
capacity and preserves failed drafts; the server remains authoritative for the 12-chart limit.
Registry chart implementations and the SQL console load on demand within the existing bundle budget.
Goal URLs are built by `utils/goalDeepLink.js`; `useGoalDeepLink` consumes them on the Goals page.
The filter sidebar (`AnalyticsFiltersSidebar`) composes one shared `AnalyticsScopePane` editor:
multiple charts keep optional global filters at the top, initially collapsed and using the same
section styling and editor/tray collapse behavior as chart filters, above
keyboard-accessible chart tabs with independent Filters and Group by sections. Chart scope lives in
`windowState.localFilters` and round-trips with saved layouts. The shared editor orders Filters
(Time range first when chosen in single-chart views), Chart controls, then Group by. All filters,
including Time range, start hidden unless active and are chosen from a bottom tray beneath
the filter editors, with shared section padding and no separate heading. Collapsing Filters hides
both the editors and the tray while preserving their selections. `AnalyticsFilterHeader` places a
selection info icon beside each type heading (portalled tooltip on hover/focus/tap) and a Clear
button on the right; there is no separate chip row or inline selection-name preview. The tray is
`AnalyticsFilterTray`. Time range remains a global
choice in dashboards. `analyticsChartScope.resolveAnalyticsChartScope` intersects chart scope
with global scope in the shared visualization context, including both tag/session match clauses.
If a dashboard is reduced to one locally filtered chart, both scopes remain editable. The sidebar
loads on demand and its old file-size exception has been removed.
See [Analytics experience overhaul](planning/analytics-experience-overhaul.md) for phased delivery
and the remaining annotation work.

Primary code: `services/note_service.py`, `services/analytics_*`, `blueprints/notes_api.py`,
`blueprints/analytics_api.py`, and `client/src/components/analytics/`.

`services/goal_history_read_model.py` and `services/goal_note_read_model.py` are
request-scoped bulk loaders. Analytics query caching is
bounded in development/testing and bypassed in production-like multi-worker runtimes.

### Interaction contracts

Portalled controls use the shared anchored-overlay positioner so headers and narrow work cards
cannot clip them. Each overlay retains outside-pointer dismissal, focus containment, Escape
focus restoration, and viewport-safe repositioning through scroll and resize.

Circuit runs follow the same selection, lifecycle, timing, removal, metric, and note contracts
as regular session activities. The parent circuit owns its clock; rounds and members remain
structural children, and circuit notes use canonical session-note targets rather than a parallel
store. Completing a quick session completes every active activity instance, including untimed ones;
quick-entry cards (Session Detail, for quick sessions started before they were created complete) have no timer or
individual completion control; Create Session logs a new one in plan rows and completes them all at once.
Quick-entry sessions remain activity-only; standard sessions and templates own the full
circuit lifecycle. Detailed behavior is covered by the circuit component and service tests.

### SaaS and operations

Auth, quotas, admin tooling, feature flags, telemetry, email delivery, landing publication,
data export, and account deletion form the account boundary.

Product analytics is first-party. `services/tracking_plan.json` is the one list of events and their
typed properties (int/bool/enum/code; never free text): the server drops anything else, privacy.md
§2.3 must list exactly its events (`tests/unit/services/test_tracking_plan.py`), and every client call
site must name a planned event (`utils/__tests__/trackingPlan.test.js`). Signed-in events
(`utils/telemetry.js` → `product_events`) carry an in-memory visit id and app version and stop for
Global Privacy Control, Do Not Track or Settings → General → Privacy (`preferences.usage_analytics`,
also enforced on the server). Landing, demo and waitlist events (`utils/publicTelemetry.js` →
`POST /api/public/telemetry` → `web_events`) are anonymous: nothing on the device, visitors counted by
a daily-salted hash (`services/web_telemetry_service.py`); UTM/referrer travel to the demo in its links
(`utils/visitAttribution.js`) and onto the waitlist request and then `users.acquisition_source`. The KPI is
Weekly Active Practitioners (accounts completing a session in an ISO week); Admin → Usage shows it with
traffic, the conversion funnel and feature use (`services/growth_metrics_service.py`). The BigQuery export
adds `web_events` and `event_logs.owner_user_id` and deletes erased accounts' warehouse rows
(`analytics_erasures`). Once exported, product and web events older than a 35-day live window are
flushed from Postgres (`flush_exported` in `services/analytics_export_service.py`; never before they
reach BigQuery); the retention job keeps the published 180/90-day ceilings, and Admin → Usage shows the
database against its quota (`DATABASE_STORAGE_QUOTA_MB`) and activity-history size by event type.
See [Product analytics](planning/product-analytics-tracking-2026-11.md) and
[Postgres flush](planning/analytics-postgres-flush-2026-11.md). Admin → Overview is split into sub-tabs (Summary, Acquisition, Engagement, Users, Events, System; `?view=`
keeps the open one) over a single usage query (`components/admin/UsagePanel.jsx`), with compact tables and
charts from `UsageViews.module.css`; see [Overview sub-tabs](planning/admin-overview-subtabs-2026-11.md).
System loads storage from its own `GET /api/admin/usage/storage` and warns when the export or retention
job has no success in 48 hours (`data_retention_state` / `analytics_export_state`). The export job applies
the BigQuery dedupe and reporting views in `services/analytics_views.sql` after each run. The funnel splits
into a public stage (independent counts) and a cohort stage (the window's sign-ups), rating steps only
within a stage. See [Audit fixes](planning/analytics-audit-fixes-2026-11.md). Operational event history is
retained for admin analytics and export according to the documented retention controls.

Support access (plan `planning/admin-support-access-2026-12.md`): an admin views another account as its owner
through an explicit, scoped support session, not unrestricted impersonation. Admin → Users → Read/Write starts
one (`POST /api/admin/support-sessions`, `services/admin_support_service.py`, table `admin_support_sessions`,
8 h, ended by Exit); the client keeps it in this tab's sessionStorage (`client/src/support/supportSession.js`)
and names it in the `X-Support-Session` header on every request except `/api/auth/` and `/api/admin/`.
`token_required` hands such requests to `blueprints/support_access.py`, which serves them as the **viewed
user** (so user-wide reads such as goal levels and the fractal list match the owner's) unless the blueprint is
in `SUPPORT_DENIED_BLUEPRINTS` (account, auth, devices, storage, sync, agents, telemetry, admin); a root in the
path or `?root_id=` must be the target's; read-only sessions refuse writes. Audit rows: one at start, one at
end, one per write (`support_write`); reads add none. Events made in a session carry `support_session_id`
(`services/events.py` → `event_logs.support_session_id`), and owners see only `changed_by_support` in logs
and the goal timeline. Client: entering and leaving clear the query cache; while a session is open there is
no outbox, persisted cache, service worker, AI agent, onboarding or native reminders; `SupportBanner` names
the account with Exit; `useCanEdit()` hides create/edit controls in read-only and the request guard blocks
the rest. The viewed account's saved Goals views and completed colours come with the session.
`tests/integration/test_support_access.py` walks the URL map so every protected route is classified.
The Logs page (admin-only route) reads owner-scoped event history; only admins can clear a fractal's
complete log history, after explicit confirmation regardless of filters. `useLogsData` owns that
mutation and invalidates paginated and infinite history and the activity chart through the shared
`logsRoot` query key. `GET /api/<root>/logs/activity` (`LogService.get_activity_series`) returns event
counts per local day or hour (`date_trunc` on the timestamp converted to the request's `tz`; ranges up
to 366 days daily, 14 hourly; empty buckets filled; DST-aware), split into the domains in
`ACTIVITY_DOMAINS` by event-type prefix. `GET /api/<root>/logs` accepts the same `tz`, so YYYY-MM-DD
bounds are whole local days and the table matches a chart bucket; each log carries its `domain`.

Settings (`components/modals/SettingsModal.jsx`) is a shell over one component per section in
`components/settings/`, built from `SettingsSection`/`SettingsRow` (label and help left, control
right, stacking on phones) and `atoms/Switch`. Desktop uses a vertical ARIA tablist (arrow keys,
Home/End); phones get a list that drills into one section. `useVisibleSettingsSections` hides AI
Connections unless an AI flag is on or the user still has a connection to revoke, and Goal
Characteristics outside a fractal (opened from Selection, `inFractal={false}`); a `?settings=`
deep link to a hidden section falls back to General until it becomes visible.

Session tokens carry the session audience, `users.session_version`, and the original login
time. Password change/reset, admin resets, suspension, and "Sign out of all devices" increment
the version, revoking every outstanding token; a password change reissues one for the acting
device. Refresh cannot extend a session past `SESSION_MAX_LIFETIME_DAYS`.

`docs/api/openapi.json` is the API's published contract, generated by `scripts/generate_openapi.py` from the URL
map, the request validators and the response models in `contracts/`. Tests check every response of a described
endpoint against its model (`contracts/checking.py`), so a serializer field is added to `contracts/entities.py` in
the same change; CI refuses a change that would break an installed app (`contracts/compatibility.py`).

Native apps sign in per device (`services/device_auth_service.py`, `blueprints/device_auth_api.py`): a
short access token carrying `did`, and a rotating refresh token kept as hashes. A superseded token works
again only while its replacement is unused; any other reuse signs the device out. `/auth/refresh` refuses
device tokens. Builds below `MIN_SUPPORTED_BUILDS` get 426 `client_update_required`
(`blueprints/client_version.py`).

Device sync reads a change log. Statement triggers (`models/sync.py`, frozen in migration `e5d9b2a7f3c8`)
record which entity each write touched, keyed by transaction id; `services/sync_feed_service.py` serves
`GET /api/sync/snapshot` and `/api/sync/changes`, never past the oldest running transaction. Every
fractal-reachable table must be an entity, a child or excluded there (`tests/integration/test_sync_feed_api.py`).
Deleting a fractal reports only its root: clients drop everything under it. The demo account isn't logged.
Offline writes are the ordinary routes: `token_required` makes every keyed fractal write idempotent, creates
take the device's `id` (`@accepts_client_id`, `services/client_ids.new_id`), and updates marked `@merges`
take `_base`/`_edited_at` and merge field by field; a lost value is kept in `sync_conflicts`. Open web pages
poll the feed (`client/src/sync/changeListener.js`) and skip their own echo (`X-Client-Instance`).
What differs between a browser and a native shell is asked of `client/src/platform/` (sign-in, files, outside
links, API address); the maintainability audit rejects those browser calls elsewhere.
Native apps load private media with a one-hour media token (`POST /api/auth/media-token`), accepted only by the
media content and thumbnail routes. The goal form (`utils/goalFormPayload.js`) sends only changed fields with
their `_base`.
Offline, the web shows every screen opened on the device (`offline/queryPersistence.js`, one record per query,
bounded; reads outside sessions are dropped by a new build), and `offline/recordQueue.js` queues goals, goal notes,
new activities and templates in the outbox, one queue per fractal; a change waits for any change, in any queue,
that creates an id it mentions. Template saves carry `expected_revision`; a stale one is 409 `template_changed`. Clashes are reviewed in Settings → Sync.
A session can be started from a template offline (`offline/sessionStart.js`): the device picks or derives every id the
server would. It waits, unrefused, while another session is in progress.
`GET /api/reminders/upcoming` (`services/reminder_service.py`) is what apps schedule notifications from.
Set and value saves send the list they began from, so another device's sets survive (`merge_activity_sets`).
Merge rules are pinned by `tests/fixtures/sync_merge_cases.json`, and `tests/integration/test_sync_two_devices.py`
runs simulated devices with seeded faults against the real API. After a restore, run
`reset_sync_epoch`. Plan: `planning/native-apple-apps-2026-11.md`.
The Mac app (`desktop/`, Tauri 2) wraps the same `client/dist`: it injects `__FRACTAL_SHELL__` (`desktop/src/shell.js`)
and answers its commands in Rust (Keychain, a file per unsent change, menus, menu-bar timer, notifications,
`fractalgoals://` links). The client's side is `platform/NativeShellBridge.jsx` and `platform/reminders.js`;
`platform.capabilities` lists what the shell declares only it can do. The server must allow `tauri://localhost` in `CORS_ORIGINS`.
The iPhone app (`apple/`, SwiftUI) matches mobile web screen by screen (`apple/PARITY.md`, ADR 0006). Its code is the
`apple/FractalKit` Swift package (`swift test` on any Mac): `FractalSync` keeps a GRDB mirror of the feed with a queue of
unsent changes laid over it, the same requests and op kinds as `client/src/offline/`; `FractalDomain` ports the rules in
`tests/fixtures/`; `FractalAPI` holds types generated from `docs/api/openapi.json` (`apple/scripts/generate-api.sh`);
`FractalDesign` reads `npm run export:tokens`. Screens not yet native are the bundled `client/dist` in a web view at
`app://localhost` (also in `CORS_ORIGINS`), where the app owns the sign-in (`ownsSession`, `session_token`).
`apple/App/project.yml` is generated with XcodeGen from `apple/Tools`. Plan: `planning/iphone-app-2026-11.md`.
Cross-platform gate (`planning/inheritance-and-flowtree-time-2026-12.md`, Phase 0): on pull requests and pre-push,
`apple/scripts/check-components.mjs --since <base>` fails when the branch changes a non-web-only web component (or a
CSS module it imports) without stamping the iPhone match (`client/scripts/parity-stamp.mjs`), or changes a web module
a Swift file cites as its source without touching that port. The only way around it is an acknowledgement for that
web fingerprint in `apple/parity-pending.json` (`pending`, which fails nightly after 14 days, or `no-visible-change`).
A new overlay or screen must also be named by a visual-sweep surface (`components`), so both web widths are captured.
`apple/scripts/check-api-coverage.mjs` requires every OpenAPI route to be called by FractalKit or declared web-only
(`apple/api-coverage.json`, whose baseline only shrinks). `npm run check:fixtures` fails when a shared fixture is stale.

Rate limits key on the real client: `request_identity.py` trusts `X-Forwarded-For` only for
requests attested by the nginx frontend's `TRUSTED_PROXY_SECRET`, at `TRUSTED_PROXY_HOPS`.
Production refuses to start without both. Uncaught database and application errors return the
standard JSON 500 from `blueprints/error_handlers.py`. See the
[proxy and sessions runbook](docs/architecture/PROXY_AND_SESSIONS_RUNBOOK.md).

## Repository map

AI agent harness: [implementation plan](planning/ai-agent-harness.md) and
[production review with latest intent addendum](planning/ai-agent-harness-production-review-2026-09-20.md).
The current implementation contains delegated OAuth/MCP, reviewed proposal execution,
and a fully embedded, persistent chat shell backed by the gated provider worker.
The September 22 target replaces the handoff-first flow, removes manual entity-focus
selection, and supports reviewed create/update proposals across goals, sessions,
activities, metrics, programs, notes and templates, plus `set_goal_sequence` to order sibling goals. The agent discovers scoped context
automatically; users preview and accept an immutable proposal before domain writes occur.
Existing domain services remain canonical. Optional connectors have separate release
gates. The embedded vertical slice and local correctness fixes are implemented behind
feature flags; provider, browser, operations and deployment evidence remain release gates.

- `app.py`, `config.py`, `extensions.py`, `request_identity.py` — application/runtime setup
- `blueprints/` — HTTP routes
- `services/` — domain logic and read models; large services compose private `_<domain>_*.py`
  mixins or modules behind a stable public module (goals, sessions, progress, analytics,
  serializers, landing publication, completion handlers, admin)
- `models/` — ORM models and database session setup
- `validators/` — input validation
- `migrations/` — Alembic revisions
- `client/` — React application
- `desktop/` — the Mac app's shell around the client build ([README](desktop/README.md))
- `apple/` — the iPhone app: `FractalKit` (its code and tests), `App` (the XcodeGen target), `PARITY.md`
- `tests/unit`, `tests/integration`, `tests/performance` — backend verification layers
- `docs/architecture/` — standing decisions and runbooks
- `planning/` — detailed feature specs, audits, and delivery records
- `scripts/`, `run-tests.sh` — operational and quality tooling

## Testing and quality

Use `./run-tests.sh` as the canonical entry point:

- `./run-tests.sh backend` / `frontend` / `all`
- `./run-tests.sh coverage`
- `./run-tests.sh browser` / `restore-drill`
- `./run-tests.sh lint` (includes type checks and both maintainability gates)
- `./run-tests.sh typecheck`
- `./run-tests.sh maintain`
- `./run-tests.sh audit`
- `./run-tests.sh file <path>`

Backend CI gates migration health, one complete unit/integration/performance/e2e
coverage run, a production dependency audit, a logical backup/restore drill, and both
the backend and isolated MCP adapter production containers. Consolidating the test
layers avoids executing the same backend tests again only to collect coverage.
`pytest.ini` owns the services/blueprints coverage scope and ratcheted threshold;
`scripts/check_backend_coverage_gate.py` prevents CI from stripping it through `addopts`.
`scripts/check_backend_maintainability.py` caps oversized backend modules and exception debt.
Static types ratchet: basedpyright checks all backend application code against
`.basedpyright/baseline.json` (new errors fail; fixed ones drop out), and TypeScript `checkJs`
covers the client API layer, query keys, and pure view models with zero errors.
Frontend CI gates its production dependency audit, zero-warning lint, all-source
coverage, production build, responsive source checks, maintainability budgets, and
desktop/mobile Chromium workflows against the real Flask app and a disposable
PostgreSQL database. It also builds the nginx container and verifies security headers on the
app shell, deep links, service-worker files and error responses through
`scripts/check_frontend_headers.py`; shared nginx header includes preserve location-level
cache policies without losing CSP or the other headers.

`npm run sweep` (in `client/`) is the visual review loop: every surface in `client/e2e/sweep/manifest.js`
(routes, plus modals opened by a step) is captured at 360/390/768/1440px in light and dark against the
read-only showcase fractal and admin user (`scripts/browser_showcase_seed.py`), with horizontal
overflow, touch-target (24px minimum, 40px recommended) and axe findings per capture. It writes the
`client/sweep-results/index.html` contact sheet; `SWEEP_ENFORCE=1` turns the findings into failures.
`npm run sweep:quick` covers phone and desktop in both themes (about half the captures) for fast local
checks. `.github/workflows/visual-sweep.yml` enforces it beside Frontend CI: the quick set on pull
requests that touch the client, every viewport nightly and on demand; captures retry once.
Add a manifest entry for every new page, modal or sheet.

Test speed: logic-only Vitest files start with `// @vitest-environment node` (no jsdom; `src/test/setup.js`
loads the DOM helpers only where a window exists), so new pure-logic tests should too. The browser
workflow suite signs `browser_user` in once (`e2e/auth.setup.js` → `e2e/.auth/`, read with
`apiToken()` from `e2e/support/session.js`); specs start signed in, and one that tests the sign-in
itself opts out with an empty `storageState`. `scripts/browser_test_server.py` serves through
Gunicorn (`BROWSER_SERVER_WORKERS`, default 3), forking only after releasing its database connections
and tearing down only in the owning process. `npm run test:browser:smoke` runs one journey per area on
desktop for quick local checks; CI runs the full suite. `npm run smoke` in `desktop/` drives the built Mac app
itself (sign-in, restart, menu-bar timer, offline edit kept across a quit) against the same test server.
`FRACTAL_TEST_SERVER=http://127.0.0.1:8012 swift test` in `apple/FractalKit` runs the iPhone engine's live suite
(shared merge cases, two devices offline, seeded lost answers) against it too.

Shared frontend test doubles live in `client/src/test/` (excluded from coverage), e.g.
`test/programs/` for the FullCalendar mock and Days fixtures; test files register them with
`vi.mock(path, () => import(helper))`.

`run-tests.sh` runs backend pytest through `scripts/run_isolated_backend_tests.py`, which
creates and drops a uniquely named disposable testing database. `FRACTAL_TEST_DATABASE_URL`
keeps that isolation through repeated test-environment bootstraps.
Backend tests build the schema once per pytest session and clear ORM rows in dependency
order between tests, preserving real commit and independent-connection semantics. Frontend tests use
four isolated Vitest threads. The `all` command runs the complete backend and frontend
suites concurrently and reports each result, reducing wall time without removing tests.
The delegated MCP adapter has a separate offline-capable unit suite at
`agent_adapter/tests/`, run with `./run-tests.sh agent-adapter` and in CI against the
pinned MCP SDK. Its runtime dependencies remain isolated from the Flask application.
See `tests/README.md` for full-suite execution details.

Standing review rules—including boundary-case tests, broad-exception criteria, large-file
ownership seams, commit hygiene, and high-churn manual QA—live in
[Engineering Quality Policy](docs/architecture/ENGINEERING_QUALITY_POLICY.md).

The current backlog assessment and item-level evidence live in
[Backlog Quality Audit — September 2026](planning/backlog-quality-audit-2026-09.md).
The broader production assessment, release-gate gaps, and test-speed evidence are in
[Production Quality Audit — September 7, 2026](planning/production-quality-audit-2026-09-07.md).
The current code-quality and security assessment, its remediation, and the rerun evidence are in
[Code Quality and Security Audit — October 28, 2026](planning/code-quality-security-audit-2026-10-28.md).
The independent assessment of those changes and its round 2 remediation are in
[Remediation Review — October 29, 2026](planning/remediation-independent-review-2026-10-29.md).
Cloud Build deploys pass a CI gate, a verified pre-migration dump, and candidate smoke checks
before promotion (`scripts/deploy_gates.py`, runbook §5). Program browser specs also run in a
`desktop-late` project whose local date trails UTC, sharing `client/e2e/support/`.
The nginx shell CSP forbids inline script (boot logic lives in `client/public/boot/shell.js`);
`client/scripts/check-csp-enforcement.mjs` proves it in a real browser against the built container.
Read-path query and payload budgets for a power-user-sized account live in
`tests/performance/test_power_account_budgets.py`; the performance pass that introduced them is in
[Performance Pass — September 2026](planning/performance-pass-2026-09.md).
History scaling guards live in `tests/performance/test_history_scaling.py`; authenticated
static dependency budgets live in `client/scripts/bundle-budgets.mjs`; large-list/tree browser
checks live in `client/e2e/performance.spec.js`. The measured baseline and remediation evidence
are in [Performance Audit — October 12, 2026](planning/performance-audit-2026-10-12.md).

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
- Keep this file a map; link to details instead of embedding a changelog.
