# iPhone parity: finish Goal Detail, then Session Detail (with side pane), then Programs

## Context

The iPhone app (Stage 2 of `planning/iphone-app-2026-11.md`) rebuilds each mobile-web screen natively until
it matches feature for feature and side by side. Done and committed: header, Goals (hierarchy + tree),
Sessions (+ filter pane), Notes (+ filter sheet), Goal Detail pass 1 (header, Details, Notes, Edit
name/description/due). You asked to fully finish Goal Detail, then Session Detail with its side pane,
then Programs.

The three explorations set the shape of the work:

- **Goal Detail.** Only goal create/update and notes are offline on the web, and Swift already has all
  five ops (`FractalSync/RecordOps.swift`). Everything else is direct API and online only.
  - Endpoints: complete/uncomplete, pause, move, sequence, convert level, copy, delete, associations,
    charts, condition progress and evidence, reviews, completion note, timeline/heatmap.
  - Parity therefore means calling the same endpoints online. Offline they say "needs a connection"
    as the web does.
- **Session Detail.** About 16k web lines (75 components + circuits). Every write is one of 21+
  session op kinds replayed by the outbox (`client/src/offline/sessionOps.js`, `sessionOpHandlers.js`,
  `circuitOps.js`), each with an optimistic patch.
  - The native `Effect` layer (`FractalSync/Effects.swift`) can set, upsert and remove by key or
    element `id`.
  - But the session record repeats each instance in `activity_instances[]`,
    `session_data.sections[].exercises[]` and `sections[].items[].activity`. Circuit runs live only in
    `items[].circuit`, and sections and items have no ids. So session ops need a small Effect
    extension before anything else.
- **Programs.** One page (`ProgramCalendarPage.jsx`), with a month calendar, a Days view and a bottom
  sheet (Details | Goals; day and range scopes).
  - Most reads are API read models: `calendar-feed`, `day-read-model`, metrics, plans, periods.
  - All writes are direct API calls, with no outbox ops on the web.
  - The block-week and goal-window math have shared fixtures.

## Grade: the codebase today, against this plan

| Area | Grade | Why |
|---|---|---|
| Server for these screens | **A** | Every endpoint exists, is validated and is idempotent where it writes; the feed embeds sessions with instances, sets, tags, circuits; a server contract (`serverContract.json`) pins session op fields |
| Web as the reference | **A-** | Clear components and pure op helpers with tests; the per-screen behaviour is all there to port. Minus: Session Detail's mutation hook is 779 lines, so some rules are spread across hooks |
| Native write layer | **C+** | Op log, coalescing, superseding, clock correction and overlays are solid. Effects can't address section items or circuit runs, and there is no session op builder |
| Native reads | **B-** | The mirror has every synced entity. API-only reads (timeline, heatmap, goals-view, progress, history, program read models) have no typed client or cache pattern yet beyond `Mirror.cache` |
| Native UI for these screens | **D** | Goal Detail pass 1 only; no Session Detail; no Programs |
| Parity evidence | **B** | `parity-capture.sh` and the PARITY gate work. There are no captures for Session Detail or Programs yet, and no XCUITest journeys for writes |

**Overall: C+.** The server and web are ready. The native work is a write-layer extension, a read cache
pattern, and three large screens.

## S+ plan

### Phase A: shared foundations (first, used by all three screens)

1. **`OnlineAPI` read cache** (`FractalFeatures/Common/CachedRead.swift`):
   - A typed `get` that returns the cached answer at once, then the server's when online, storing it
     in `Mirror.cache` under a key per endpoint and parameters.
   - Used for timeline, heatmap, goals-view, progress, history, previous and carried notes, and the
     program read models.
   - Shows "Showing what this phone kept. Connect to refresh." when stale and offline.
2. **Online-only actions** (`FractalFeatures/Common/OnlineAction.swift`):
   - Run a direct API write, then `app.syncNow()`.
   - On a network failure, show the web's wording ("You're offline…"); otherwise the server's error
     message.
   - One helper for every online-only button (goal complete, pause, move, program writes…).
3. **Effect addressing for sessions** (`FractalSync/Effects.swift`): add
   - a `PathStep.match(field, value)` step (an array element whose `field` equals `value`, e.g.
     `activity_instance_id`, `circuit_run_id`), and
   - an `Edit.insert(path, value, at:)` edit (idempotent by the inserted element's id or match field).

   Unit tests over the session record's real shape (from the feed's serializer), with the overlay and
   catch-up rules unchanged.
4. **Shared sheet and dialogs**:
   - Reuse `BottomSheet`, `SidePaneHeader`, `PickerDialog` and `FlowLayout`.
   - Add a `ConfirmDialog` matching `DeleteConfirmModal`, and a typed-confirmation variant for goal
     delete.

### Phase B: finish Goal Detail (`components/GoalDetailModal.jsx` and its children)

1. **Full edit and create** (`GoalEditForm.jsx`, `useGoalForm.js`, `goalFormPayload.js`):
   - Fields: start date, deadline (hidden for execution levels) with the soft due-date warnings
     (`GoalDeadlineRules` is ported), review cadence (pairs sent together), and the completion editor
     (manual / via children / activity threshold) with `condition/preview`.
   - Create-child from the footer: the level picker when more than one child level fits,
     `record.goal.create` queued as the web does, and activities chosen before the goal exists saved
     after it.
   - Port `buildConditionPayload` / `validateConditionDraft` with tests.
   - Fix Swift `goalUpdate` to keep the web's field pairs.
2. **Complete and uncomplete** (`GoalCompletionModal`, `GoalUncompletionModal`):
   - The completion note (queued note create) and begin-next / pause-next.
   - `PATCH /goals/{id}/complete` (online); "Undo begin next" via `sequence-hold`.
   - The completed footer's gradient button.
3. **Options** (`GoalOptionsView.jsx` and sub-views), all online:
   - copy, pause/resume, move (eligible parents with search), sequence (track create, edit, delete,
     reorder), convert level, and delete with typed confirmation and the note count.
4. **Timeline tab** (`GoalActivityHeatmap`, `GoalTimelineFeed`, `GoalTimelineEntries`,
   `goalTimelineViewModel.js`, `ActivityTimelineCard`):
   - Calendar heatmap (reusing `CalendarHeatmapView`, with milestone and paused marks), day detail,
     and the paged entries feed with "include children".
   - Port `normalizeTimelineEntry` with a fixture exported from the JS, so the event labels match.
5. **Activities tab** (`ActivityAssociator.jsx`): linked and inherited groups and activities; add or
   remove via `associations/batch`; inherit toggle; inline group create.
   - The inline activity builder opens the web's builder until Activities is native (Step 3 in the
     stage plan).
6. **Details tab completion**:
   - Condition progress bar and evidence chart (Swift Charts).
   - Child icon row; a threshold's sentence (port `describeCondition`).
   - Goal charts carousel: add, remove and reorder online; each chart drawn from its saved view's
     series.
   - Review prompt, form and banner; completion-note prompt and composer; description media.
7. **"Goal Detail" PARITY rows all ticked.** Captures cover every tab and option sub-view, light and
   dark, 390 and 440.

### Phase C: Session Detail with its side pane (`pages/SessionDetail.jsx`, `components/sessionDetail/*`, `components/circuits/*`)

1. **`SessionOps` builder** (`FractalSync/SessionOps.swift`):
   - Every kind in the exploration's table (`session.update`, `timer`, `pause`/`resume`,
     `activity.add`/`remove`, `instance.update`/`tags`/`progress-comparison`/`progress-chart`/
     `goal-link`, `set.tags`, `note.*`, `circuit.*`, `quick.complete`).
   - The same paths, bodies, scope, coalesce keys and supersedes as the web.
   - Effects computed at draft time by Swift ports of `applyTimerAction`, `applySessionPause/Resume`,
     `applySessionCompletion`, `buildPlaceholderInstance`, `insertCircuitItem`, `addRoundToRun`,
     `cascadeMemberMetric`.
   - **Shared conformance:**
     - New `tests/fixtures/session_op_cases.json`, exported from the JS helpers: an op's input, then
       its request and its patched session.
     - Consumed by the web's `sessionOps` / `circuitOps` tests and the Swift tests, plus the existing
       `serverContract.json` field sets.
   - Integration: a session driven offline on the simulator then reconnected must equal a fresh
     snapshot.
2. **Page and dock**:
   - The section column; the fixed dock (Details | Progress) opening the side pane as the bottom sheet
     (`SessionDetailPaneLayout`).
   - The quick-session workspace; the sync indicator with pending and rejected review.
3. **Activity card** (`SessionActivityItem(View)`, `useMetricDrafts`, `MetricValueEditor`,
   `useRelativeTimeAdjustment`, `TimerConflictAction`):
   - Timer start, instant complete, complete, reset, edit times, countdown target.
   - Sets: add, remove, edit, cascade; single metrics; `base_sets` and `base_metrics`.
   - "···" (duplicate, copy previous, clear, delete with notes confirm); plan chips and progress
     summary.
   - Tags (`ActivityTagEditor`: pick, create, edit, archive); goal link.
4. **Sections and adding**:
   - Select, reorder (draft `session_data`), and the section activity selector sheet (pick an activity
     or circuit, scoped goal auto-link).
   - Creating a definition opens the web builder until Activities and Circuits are native.
5. **Circuits** (`CircuitRunCard`, timer controls, member metrics, rounds, tags, notes): every
   `session.circuit.*` op.
6. **Side pane, Details**:
   - Info panel (start and end edits), complete/uncomplete (with the paused hint), Options modal
     (save as template, duplicate, pause/resume, delete).
   - Goal hierarchy panel via `goals-view` (cached), with scope adjust, sub-goal create and goal detail
     (reusing Phase B).
   - Session notes with previous and carried notes, attachments, pins and carry-forward.
7. **Side pane, Progress**:
   - Activity picker, past-sessions timeline, compare controls, and the progress chart (Swift Charts)
     with goal lines.
   - Expanded chart; settings saved through `instance.progress-chart`.
8. **Sessions list and Notes links** open Session Detail natively. The "Session Detail" PARITY rows
   are all ticked; captures cover a session in progress, paused, completed, quick, and with a circuit.

### Phase D: Programs (`pages/ProgramCalendarPage.jsx`, `components/programs/*`)

1. **Domain ports with their fixtures**: `programBlockWeeks.js` (`block_weeks_cases.json`),
   `programGoalWindow.js` (`program_goal_window_cases.json`), `programDaySchedule.js`,
   `programDayState.js`, `programViewModel.js` (block labels and colours).
2. **Reads**: `calendar-feed` (chunked by month, with ETag), `day-read-model`, metrics, plans,
   periods, all through the Phase A cache. The synced program record supplies blocks and day
   definitions offline.
3. **Calendar view** (phone):
   - The month grid with block labels, program labels, day-status marks, streak decorations, and
     events (occurrences, completed sessions, periods, deadlines).
   - The continuous weeks mode; tap a day; multi-select with the bulk status bar; add a block from a
     selection; Today.
4. **Days view**: the day-definition navigator (reorder), session plan cards, executed sessions, the
   goal panel.
5. **The sheet** (Details | Goals; day and range scopes):
   - Overview metrics and blocks panel.
   - Day pane: status, credit/exclude, schedule, unschedule, move, plan edit, date note.
   - Range: create block, create period.
6. **Modals**: Program Options (edit, delete, duplicate, plan event, create, other programs, goals),
   Program Builder, Block, Day (templates, weekdays and repeats, dates, conditions, minimums, goals,
   notes), Calendar Period, Delete.
7. **Writes online**, as on the web, through `OnlineAction`; goal edits reuse Goal Detail. The header
   section and Notes links open Programs natively. PARITY rows are ticked, with captures.

### Order and checkpoints

- **Order:** A, then B, then C, then D.
- **Per pass:** each screen is built pass by pass with the same loop: port from React and CSS, measure,
  `parity-capture.sh` in light and dark at 390 and 440, tick the rows.
- **Commits:** at the end of each phase, and when you ask.
- **Plan record:** `planning/iphone-app-2026-11.md` gets a row per pass.

## Critical files

- **New, native:**
  - `FractalFeatures/Common/{CachedRead,OnlineAction}.swift`
  - `FractalSync/SessionOps.swift`
  - `FractalFeatures/Goals/{GoalForm,GoalOptions,GoalTimeline,GoalActivities}*.swift`
  - `FractalFeatures/SessionDetail/*`, `FractalUI/SessionDetail/*`
  - `FractalFeatures/Programs/*`, `FractalUI/Programs/*`
  - Domain ports in `FractalDomain/`
- **Changed:** `FractalSync/Effects.swift` (match step, insert edit), `RecordOps.swift` (goal update
  pairs), `FractalUI/Goals/GoalDetailView.swift`, `Root/RootView.swift` and `Route.swift` (native
  session and program routes), `apple/PARITY.md`, `apple/App/UITests/ParityCaptureTests.swift`.
- **Fixtures and exporters:** `tests/fixtures/session_op_cases.json` and
  `goal_timeline_entry_cases.json`, with exporters in `client/scripts/` next to
  `export-flow-tree-layout.mjs`.
- **Web reused as the reference:** the files named per phase above, plus `client/src/offline/*`,
  `serverContract.json`, `planning/programs-domain-reference.md`.

## Verification

- `swift test` in `apple/FractalKit` must pass every new suite:
  - Effects match and insert
  - session op cases from the shared fixture
  - condition payload and validation
  - timeline entry normalisation
  - block weeks and goal window fixtures
- `./run-tests.sh frontend` for the new fixture exporters' JS tests, and `backend` for the offline
  contract test.
- **XCUITest journeys** against `browser_test_server.py`:
  - complete and uncomplete a goal;
  - add a child goal offline, then reconnect;
  - run a session offline (start a timer, log sets, add an activity, add a circuit round, complete),
    reconnect, and check the web shows the same session;
  - mark a program day complete.
- `apple/scripts/parity-capture.sh` side by side for every new surface, light and dark, iPhone 16e and
  Pro Max; `node apple/scripts/check-parity.mjs`; all PARITY rows for Goal Detail, Session Detail and
  Programs ticked.

## Progress

### Phase B — Goal Detail (committed 42684a3e)

Done: full edit and create, complete/uncomplete with notes and sequences, Options (copy, pause, move,
sequence, convert, delete), Timeline tab, Activities tab. Left for polish: the Details tab's condition
progress and chart, child icon row, charts carousel, reviews, completion-note prompt, description media;
the activity picker's group selection and inline group create.

### Phase C — Session Detail, first pass

Done:
- `FractalSync/SessionOps.swift`: session update/complete, pause, resume, timers (start, switch, complete,
  reset), instance updates with `base_sets`/`base_metrics` and coalescing, add/remove activity, goal link,
  tags, progress comparison, session notes. Effects reach every copy of an instance in the record.
- `tests/fixtures/session_op_cases.json` from `client/scripts/export-session-op-cases.mjs` (the web's own
  `sessionOps.js`), checked by `SessionOpTests`.
- `FractalDomain/MetricValues.swift`: metric precision, input text, storage (with arithmetic), empty sets,
  and the time-expression grammar, with tests.
- Native screen (`FractalUI/SessionDetail/`): sections with live durations and averages, activity cards
  (order rail, times, Start/Reset/Complete, countdowns, sets and single metrics, ± math keys, cascade,
  yields and ▲% deltas, totals, notes, ··· options), the dock and the side pane sheet (Details: info,
  complete, options, goal hierarchy, session notes; Progress: activity, comparison, past sessions).
- `Route.page` sends every web session link to the native screen.

Left: circuits (shown as a summary card), tags editor, goal-link control and scope, the progress chart,
note attachments, templates and carry-forward, the paused hint styling, Options' save-as-template and
duplicate, creating definitions from the add-activity sheet.

### Phase D — Programs, first pass

Done: `FractalFeatures/Programs/ProgramCalendarModel.swift` reads `programs/calendar-feed` for the six
weeks on screen (cached per range for offline) and computes each day's mark as
`getProgramDayStatusSymbol` does. `FractalUI/Programs/ProgramsView.swift` draws the toolbar, month
navigation, the six-week grid (program shading, block and program labels, completed-session chips,
✓ ✗ ☾ ○ marks, today), the day sheet (program and block, status with Mark complete / Mark rest / Use
automatic status sent online to `day-statuses`, scheduled days, completed sessions that open natively)
and the sidebar's program overview. The header's PROGRAMS tab and web program links open it.

Left: the Days view, Continuous weeks, Select Days with the bulk status bar, block and period
creation from a range, the day pane's credit/exclude, schedule, move and plan edits, date notes,
Program Options and its modals (builder, block, day, period, delete), metrics, goals in the sheet,
and the rest-with-evidence confirmation.

### Burn-down, 2026-11-28 (uncommitted)

Closed:
- Programs: Select Days with the bulk status bar (sent per program), Continuous (52 weeks; the feed is
  read a month per request, as it takes at most 62 days, and merged), the Days view and its day navigator.
- Session Detail: the tag editor (instance and set tags, single-select families, create/restore a
  tag), linking an activity to session goals, circuits (`FractalSync/CircuitOps.swift`: start,
  complete, reset, delete, add/remove round, member metrics, copy-down, adding a run with the
  server's derived ids; checked against new circuit cases in `session_op_cases.json`), the Progress
  chart (`ProgressSeries`: scatter and trends as ScatterPlot/MetricTrendsChart reduce sets), Save as
  Template and Duplicate in Options.
- Goal Detail: the Completion section (condition sentence, live progress bar from
  `condition-progress`, "already meets this" prompt, child goal icon row), the completion note card,
  the review prompt/banner, the review form, and turning reviews on.

Still open: the goal charts carousel and description media; the activity picker's group selection
and group create; Program Options and its modals (builder, block, day, period, delete), the day
pane's credit/exclude, schedule, move and plan edits, date notes; session note attachments and
carry-forward; the relative time adjuster (+10m) on time fields; circuit tags; dark and 440pt captures.

### Pass, 2026-11-28 (after 917d2f91, uncommitted)

Closed:
- The "+10m" adjuster (`useRelativeTimeAdjustment`, `TimeExpression`) on activity start/stop, and editing
  the session's own start and end in the Details pane, both with `validateTimerRange`.
- Session notes: attachments uploaded to the connected Google Drive or Dropbox through the resumable
  upload (`Media.upload`, as `runCloudUpload`), shown with media-token URLs; pinning to the next
  session or activity (`SessionOps.carryForward`) and notes carried in from earlier sessions.
- Programs: Program Options (edit, delete with session count, duplicate with
  `duplicateProgramStructure`, plan an event, create, other programs, program goals), the block, day and
  event forms, "+ Add Block" and "Plan event…" from a selection, block and day editing from the sidebar,
  and the day sheet's schedule, unschedule, move, session credit (`sessionCreditActions`) and date notes,
  from the day read model.
- Goal Detail: the charts carousel (attach, remove, the saved-view picker with `viewAttachProblem`), and
  the threshold chart drawn natively from `condition/evidence` (`GoalConditionSeries`, a port of
  `buildConditionSeries`); a saved Analytics view opens Analytics until Analytics is native.

Still open: saved Analytics views drawn natively (they need the Analytics charts), the day form's
activity conditions and the session plan editor, circuit tags, dark and 440pt captures.

### Pass, 2026-11-28 (after 7d88b542, uncommitted)

Closed:
- Circuit tags: `CircuitOps.tag` (applyTagChange, checked against new circuit cases), with a tag row on
  the run and each round.
- The program day form's activity conditions (activity, Required, Containing/Exactly tags), counted in
  the completion minimum.
- The session plan editor in the Days view: a date strip, then each template's plan card (items
  reordered, removed or added; planned sets or values; notes; Save, Discard, Reset to template, Pull
  changes, Add to this day; past dates read-only), with `Prescription` and `PlanDraft` ported from
  prescriptionModel.js and sessionPlanDraft.js.
- Saved Analytics views on a goal: one activity's scatter plot, metric trends or activity trend are
  drawn natively from `analytics-evidence` (`SavedViewChart`, normalizeVisualizationState's legacy and
  keyed state). Goal and session views, and views across activities, open Analytics until Analytics is
  native.
- Captures in dark (iPhone 16e) and at 440pt (iPhone 17 Pro Max). Fixed from them: program days now tint
  with the block's or program's colour at the web's 18%/32% weight, "Continuous" no longer wraps, and a
  goal's due date shows its calendar date as the web does (it had shifted a day in time zones behind UTC).

Still open: native Analytics (its goal and session charts and the Analytics page), circuit plans
(rounds) in the plan editor, the plan item's tag editor.
