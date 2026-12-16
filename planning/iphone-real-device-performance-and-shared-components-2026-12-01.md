# iPhone: fast and responsive on real data, then one goal hierarchy, one goal picker and one activity picker

## Context

The first install on a real phone (iPhone 13 Pro, iOS 26.6.1, a production account) turned up 11 problems,
logged in `apple/dogfood.md` (2026-12-01). They fall into three groups:

| Group | What you saw |
|---|---|
| **Speed** | The app feels unresponsive; creating a session shows a long spinner; Goal Detail stops at the bottom of the screen with placeholder data |
| **Page shell** | Switching pages wipes across; the grid background jumps while a session loads; no empty state while a page loads |
| **Shared components** | Activity instances can't be selected by tapping; goal hierarchies differ (Programs, the goal filter); goal picker modals differ; the activity picker has no groups; Goal Detail → Associate Activities doesn't match the web |

What the code shows behind each group:

1. **Speed.** There are four causes, and they compound:
   - **The install is a Debug build.** Swift runs without optimisation, which slows SwiftUI and JSON decoding several times over. `device-install.sh` builds `-configuration Debug`.
   - **Every screen re-reads whole tables on any write.** `Mirror.observe(type:)` (`FractalSync/Mirror.swift:99`) builds a GRDB `ValueObservation` that tracks the entire `records` and `ops` tables.
     - Any write (each 15 s poll, each sync page, each acked-op cleanup in `Puller.run`) re-runs all 23 observations on every open screen.
     - Each re-run decodes every row of its type with `JSONDecoder`.
     - On a real account that's thousands of rows decoded every few seconds.
   - **Screens observe more than they show.** Goal Detail watches every goal, activity, group and program before it can draw one goal (`GoalDetailModel.observe`).
   - **Online actions wait for a full sync.** `OnlineAction.send` (`Common/Online.swift:68`) awaits `app.syncNow()` after the request. So creating a session spins through a whole pull and the re-run of every observation, even though a local-first path already exists (`SessionStart.offline`).
2. **Page shell.**
   - Top-level pages are pushed onto a `NavigationStack` (`Root/RootView.swift:115`), so every switch is a sideways push.
   - Each page draws its own `.gridPaper()`, so the grid slides with the page. The web keeps the grid still and swaps only the content.
3. **Shared components.**
   - **Tapping an activity:** only a card's name column has the tap (`SessionActivityCard.swift:160`), where the web selects on a tap anywhere on the card.
   - **Goal hierarchy:** one hierarchy component is right, `GoalHierarchyRows` (Session Detail's Details pane). Nothing else uses it: Programs, the filters and the pickers draw goal trees their own way.
   - **Goal picker:** one `GoalPicker` (`Components/FilterPane.swift:561`) serves 8 callers but isn't the web's.
   - **Activity picker:** `ActivityPicker` (`FilterPane.swift:484`) is a flat, sectioned list. The web's `ActivitySelectorPanel` browses groups first.

## Grade: where things stand, for "an app that feels native and matches the web on real data"

| Area | Grade | Why |
|---|---|---|
| Speed on a real account | **D** | Whole-table re-decodes on any write; online actions wait for a full sync; Debug build on device |
| Measuring speed | **F** | No speed numbers, no large test account; the parity runs use a small seed, so none of this showed |
| Page shell and loading states | **D** | Pages push and slide with their grid; most screens show a spinner or placeholders, not the web's empty states |
| Shared goal and activity components | **C−** | The hierarchy is right in one place only; one picker serves 8 callers but isn't the web's; the activity picker has no groups |
| Visual parity, per overlay | **B−** | 72/94 frames; the contents comparison is in place and working through the gaps |
| Dogfood loop | **C** | Install works; issues are logged; nothing yet turns them into guards |

**Overall: D+.** Parity is improving, but the app isn't fast enough to use daily, and the tests never showed it.

## Performance strategy (all screens)

### Targets

| Moment | Target |
|---|---|
| Tap → visible response | < 100 ms |
| Open a page or modal → real content | < 300 ms, from what's on the phone |
| Animations and scrolling | no dropped frames (16 ms per frame; 8 ms at 120 Hz) |
| Launch → your data | < 1 s warm, cached data first |
| Idle | near-zero CPU |
| Saving | instant on screen; the server catches up in the background |

### Five layers, fixed from the bottom up

1. **Storage reads only what changed, and only what's shown.**
   - Per-type observation.
   - Decode each row once and keep it.
   - Indexed columns for the fields screens query by (session, goal, date).
   - Paged long lists.
   - Sync writes one transaction per page, and nothing when nothing changed.
2. **View models compute derived data once, off the main thread.** Tree layout, groupings, stats and filters are computed when the data changes and cached. Views get small typed values, not raw JSON.
3. **Views redraw only what changed.**
   - Small views with narrow dependencies.
   - Lazy lists.
   - Canvas drawing for the goal tree and charts.
   - No layout feedback loops.
4. **The person never waits.**
   - Every action updates the screen at once and syncs in the background, through the op queue.
   - Pages keep their state between switches; the shell and grid stay still; the last visit's data shows instantly.
   - Animations run on content that's ready; reads start after a transition, never during it.
5. **Measurement keeps it fast.**
   - A large seed.
   - XCTest metrics (clock, CPU, signpost hitches) with budgets in the nightly run.
   - `os_signpost` markers.
   - A main-thread watchdog in test builds (stalls over 100 ms).
   - MetricKit (launch, hangs, hitches) from TestFlight onward.

**Rollout:** Goal Detail, then measurement (step 2), storage and sync (step 3), the shell (step 4), then a speed pass in every screen's definition of done.

## Consolidation (added 2026-12-02): one way to build each thing, on both sides

The parity checks measure how things look, not whether they're built from the shared parts. So a gap can be fixed with a one-off and still pass. From here on, consolidation is part of every fix.

**The rule (both agents):**
- A parity or speed fix uses the shared component, or adds the variant that component lacks; a one-off needs a stated reason.
- The same applies on the web: the atoms, one loading pattern, tokens.

**The ratchets (budgets only fall; they run in apple-ci and frontend-ci):**

| Check | Counts | Start |
|---|---|---|
| `check-native-literals.mjs` | hand-set sizes and colours | 1,240 |
| `check-native-reuse.mjs` (new) | hand-styled text (FGText/FGHeading), `.plain` buttons (FGButton styles), system menus (FGDropdown), system spinners (FGLoadingState), hand-drawn close glyphs (CloseButton), system confirmation dialogs (web confirm modals) | 1,194: text 944, buttons 213, menus 19, spinners 9, close 7, dialogs 2 |
| `check-web-styles.mjs` | the web's literal CSS, inline styles, raw controls | 1,685 |

**Consolidation work:**
- **Native, the agent on speed:**
  - every modal's frame from `WebModal` (title, close button, body, footer; `.fgModal` presents it). `WebModal` gains the footer variant the pickers need (Clear / Cancel / Apply), and the goal and activity picker modals and Settings move onto it. Correction: an earlier note called these two modal systems; they're one system, with some modals drawing their own frame;
  - the 19 system menus become the web's dropdown;
  - the CloseButton and loading state everywhere;
  - Session Detail and Root on the shared text and buttons.
- **Native, the agent on parity:** their screens' text and buttons move to FGText/FGHeading and the FGButton styles as part of the contents work (the same lines); missing composites (NoteCard, heatmap, legend) are built once, in `Components/`.
- **Web:**
  - resume token snapping (padding 558, gap 348, radius 218 left);
  - the user to choose the one loading pattern (`planning/web-loading-states-2026-12-01.md`), then apply it;
  - any page-level duplicate of an atom goes to the atom.

## S+ plan

### P1. Measure first, and on real-sized data (so we can prove each fix)

1. **A large test account.** Add `scripts/browser_large_seed.py` beside `browser_showcase_seed.py`: about 3 years of daily sessions, about 8,000 activity instances, 300 goals, 150 activities in groups, 2,000 notes, and programs.
   - It runs from `BROWSER_SERVER_SEED=large` on `browser_test_server.py`.
   - Sizes are set from your production account's counts. I read them once, read-only, through the app's sync snapshot, and record them in the plan.
2. **Speed tests** (`apple/App/UITests/PerformanceTests.swift`, XCTest metrics against the large seed, Release build):
   - time to first content for Goals, Sessions, Session Detail, Programs and Notes;
   - Goal Detail open-to-content;
   - Create Session tap-to-session;
   - tap-to-select on an activity card;
   - CPU while idle for 30 s on Session Detail. It should be close to zero; today the 15 s poll re-runs everything.
3. **Signposts** (`os_signpost`) around mirror fetches, decodes and sync pages, so Instruments shows where time goes on the phone.
4. **Budgets** in `apple/performance-budget.json`, checked by the tests. They only tighten:
   - first content under 300 ms;
   - Goal Detail under 200 ms;
   - Create Session under 500 ms;
   - selecting an activity under 100 ms;
   - idle CPU under 2%.

### P2. Make the data layer fast (the root cause)

1. **Observe by type, not by table.**
   - A `record_versions(type, root_id, version)` table, bumped by SQLite triggers on `records` insert, update and delete.
   - `Mirror.observe` uses `ValueObservation.tracking(region:fetch:)` with the region set to that type's version row plus `ops`.
   - A write to sessions no longer re-runs the goal tree.
   - `ops` writes that change nothing don't count: `Puller.run`'s acked-op cleanup runs only when there are acked ops.
2. **Decode once.**
   - Cache each decoded record by `(id, rowid, hash(data))` in `Mirror`, so a re-run decodes only the rows that changed.
   - Keep `.removeDuplicates()`.
3. **Narrow observations to what a screen shows.**
   - Add `observe(type:id:)` (the `id` filter already exists in `Mirror.entities`) and `observe(type:where:)` for indexed fields (`session_id`, `goal_id`), with an index on `json_extract(data,'$.session_id')`.
   - **Goal Detail:** its goal by id plus what it lists. It also starts from the goal the tree already holds, so the first frame is real data, not placeholders.
   - **Session Detail:** its session by id; its instances by `session_id`. The "another session is running" check becomes one `EXISTS` query.
4. **Don't make the person wait for sync.**
   - `OnlineAction.send` starts `syncNow()` in the background and returns once the server has answered.
   - It writes the server's echoed record into the mirror straight away (`Mirror.apply` of the response), so the next screen has it.
   - **Create Session** goes local-first whenever `SessionStart.offline` can build the op (the template's activities are on the phone), and online only when it can't. It opens the session at once; the queue sends it. The existing journey `testStartASessionOfflineThenReconnect` already covers that path.
5. **Release builds on the phone.**
   - `device-install.sh` builds `-configuration Release` with dev signing, keeping `FRACTAL_API_URL` from its argument.
   - `--debug` keeps the old behaviour.

### P3. One page shell, as the web has it

1. **An `AppShell`** owns the static `GridPaper` and `AppHeader` once, behind and above every page.
   - Top-level pages (Goals, Sessions, Notes, Programs, Analytics, Activities, Templates, Settings) switch by replacing the shell's page with no animation, as the web's router does.
   - The `NavigationStack` keeps only true drill-ins: Session Detail, Create Session, a program.
   - Pages drop their own `.gridPaper()`.
2. **Empty states while loading**, matching the web's loading text and layout:
   - each page model exposes `loaded` (several already do);
   - pages show the web's empty or loading state on the still grid until their first data arrives;
   - no full-page spinners.
3. **Goal Detail opens like the web's modal:** it fades and rises into place over 200 ms (as `FGModalHost` does) and is filled from the start (P2.3).

### P4. Shared goal components, standardised (with the other agent on the web side)

1. **One hierarchy view**, generalised from `GoalHierarchyRows` (Session Detail's, the one that's right). It becomes `FGGoalHierarchy`, the native `GoalHierarchyList`, with the web's variants: `session`, `selector`/picker (checkbox per row, select-all ancestors and descendants), `plan` (Programs) and `filter`.
   - **Native users:** the Session Detail pane, Programs' goal panel and Program Goals sheet, the goal filter in Notes, Sessions and Analytics, and every goal picker.
   - Added to the component catalogue with specimens per variant.
2. **One goal picker modal.** The other agent unifies the web's four (`GoalTreePicker`, `GoalAssociationPicker`, `GoalHierarchySelectionModal`, `GoalHierarchySelector`) into one, which is their suggestion. I then rebuild the native `GoalPicker` as that one, on `FGGoalHierarchy`, for all 8 callers.
   - Order: the web component lands first, then native follows it the same day, so neither copies a version about to change.
3. **Goal scoping on Session Detail** (planned last pass):
   - the hierarchy's goal icons become "Scope activities to …";
   - the activity picker narrows to the scoped goal;
   - the chosen card shows the goal-link control;
   - "Link to goals…" leaves the activity menu, retiring its deviation.

### P5. One activity picker, as the web's

1. **`FGActivitySelector`**, the native `ActivitySelectorPanel` plus `ActivitySearchWidget`:
   - group browsing (groups first, ungrouped last, drill in and back);
   - search across all;
   - "Use Group" where the web allows it;
   - circuits mode;
   - the scope indicator from P4.3.
   - Card or sheet presentation, sized as the web's (the filter-activity recipes are 341 pt too tall today).
2. **Callers move onto it:**
   - the Notes and Sessions activity filters;
   - Session Detail's add-activity;
   - Create Session's activity list;
   - Goal Detail → Associate Activities: `GoalActivitiesPicker` is rebuilt as the web's `ActivityAssociator` (tabs, groups, "Create New Activity Definition", "Copy Existing…", "Create New Group", Cancel / Clear / Add Selected), which closes the `goals.detail.activities` contents gap.
3. **Selecting an activity instance:** a tap anywhere on a card selects it, as `handleActivityCardClick` does. The card's own controls keep their actions, and VoiceOver keeps the name's action. A journey step taps the card body.

### P6. Make the dogfood loop stick

- **Every logged issue gets a guard** (a speed test, recipe, journey or specimen) named in its row in `dogfood.md`, and the row closes only when that guard passes.
- **The phone is checked at the end of each phase:** reinstall with `device-install.sh` (Release), go through the log, and check the four on-device items.
- **The speed tests run nightly** with the parity run, and a budget miss fails it.

## Order of work

| Step | What | Done when |
|---|---|---|
| 1 | P2.5 Release on device + P3.3/P5.3 quick fixes (card tap, Goal Detail filled from the tree) | Reinstalled; tapping a card selects it; Goal Detail opens with its data |
| 2 | P1 large seed, speed tests, signposts, budgets | Baseline numbers recorded in this plan |
| 3 | P2.1–2.4 data layer | Budgets met on the large seed; idle CPU near zero; Create Session under 500 ms |
| 4 | P3 app shell and empty states | No slide on page switches; grid still; loading states match the web |
| 5 | P4 hierarchy, then the unified picker (with the other agent), then goal scoping | Programs, filters and pickers use `FGGoalHierarchy`; one picker; "Link to goals…" deviation gone |
| 6 | P5 activity selector and its callers | Filter-activity and goal-activities recipes pass; groups browse as on the web |
| 7 | P6 on-device pass | Every 2026-12-01 dogfood row has a passing guard |

**The other agent, in parallel:** unify the web goal pickers (P4.2) and the web activity selector variants if they differ; fix the session time panel overflow; regenerate the catalogue; extend recipes to the unified pickers.

## Critical files

- **Data layer:**
  - `apple/FractalKit/Sources/FractalSync/Mirror.swift`: observe regions, version triggers, decode cache, narrow observes, and a migration for `record_versions`.
  - `FractalSync/Puller.swift`: conditional cleanup.
  - `FractalFeatures/Common/Online.swift`: background sync, apply the echo.
  - `FractalFeatures/Sessions/CreateSessionModel.swift`: local-first start.
  - `FractalFeatures/Goals/GoalDetailModel.swift`, `FractalFeatures/SessionDetail/SessionDetailModel.swift`: narrow observes.
- **Shell:** `FractalUI/Root/RootView.swift` (new `AppShell`), `FractalUI/Components/GridPaper.swift`, and the page views that drop `.gridPaper()` (for example `Goals/GoalsView.swift`, `Sessions/SessionsView.swift`).
- **Components:**
  - new `FractalUI/Components/GoalHierarchy.swift` (from `GoalHierarchyRows`) and `FractalUI/Components/ActivitySelector.swift`;
  - `FilterPane.swift` (`GoalPicker` and `ActivityPicker` become thin callers);
  - `SessionDetail/SessionActivityCard.swift` (card tap);
  - `Goals/GoalDetailScreens.swift` (`GoalActivitiesPicker` → ActivityAssociator).
- **Tests and tooling:**
  - new `scripts/browser_large_seed.py` and `apple/App/UITests/PerformanceTests.swift`;
  - new `apple/performance-budget.json`;
  - `apple/scripts/device-install.sh`;
  - `apple/dogfood.md`.
- **Reused:**
  - `Mirror.entities(_:type:rootId:id:)` and its id filter;
  - `SessionStart.offline` and the op log's overlays;
  - `GoalHierarchyRows`;
  - `FGModalHost`'s presentation;
  - `ComponentSpecs` and `WebCSS` for sizes;
  - the recipe driver and `surface-diff` for parity;
  - `check-native-literals` and `check-components`.

## Verification

- **Speed:**
  - `PerformanceTests` on the large seed, Release, before and after step 3, with the numbers recorded in this plan;
  - budgets enforced;
  - Instruments (Time Profiler plus signposts) on the phone confirms idle CPU and Goal Detail's open time.
- **Correctness:**
  - `swift test`, plus new unit tests: the observe region fires only for its type, the decode cache returns equal values, the echo applies, and a local-first start queues the right op;
  - all journeys, plus new ones: tap a card body to select it, start a session from a template and land in it, and scope activities to a goal.
- **Parity:**
  - the full recipe run on both servers;
  - `goals.detail.activities`, `*.filter-activity`, `*.filter-goal`, `programs.goals` and `session.side-pane` move to passing;
  - new specimens for `FGGoalHierarchy` variants and `FGActivitySelector`.
- **On the phone:** a Release reinstall after steps 1, 3, 4 and 6; every 2026-12-01 row in `apple/dogfood.md` is closed by a named, passing guard.
- **Ratchets:** native literals and web styles only fall; `check-components` is clean once the other agent regenerates the catalogue.

## Progress

- **2026-12-01, step 1 done.**
  - `device-install.sh` builds Release (`--debug` for Debug).
  - A tap anywhere on an activity card selects it (`testTapAnActivityCardToChooseIt`, which fails without the fix).
  - Goal Detail starts from the Goals page's goals.
- **2026-12-01, Goal Detail opening.**
  - It opens as the web's modal does (fade in plus a 4 pt rise, 200 ms, emphasized ease), not by sliding up.
  - Its reads wait for the opening.
  - Its notes reader (every note, session, goal, activity, program, template and group) starts only when notes show: the Notes tab, a completed goal, or a review link.
- **2026-12-01, step 2: measurement and the baseline.**
  - **Tooling:**
    - `FractalAPI/Perf` (signposts, plus a JSON-lines log under test);
    - `PerformanceTests`;
    - `apple/scripts/perf-run.sh`, which uses its own simulator and the large seed on 8014;
    - `perf-report.mjs` against `apple/performance-budget.json`.
  - **Baseline** (Release, iPhone 17 Pro simulator, large seed; link → content, median of 5):

    | Measure | Baseline | Budget |
    |---|---|---|
    | Goals | 4.6 s | 0.3 s |
    | Sessions | 11.4 s | 0.3 s |
    | Notes | 11.8 s | 0.3 s |
    | Programs | 4.1 s | 0.3 s |
    | Session Detail | 7.9 s | 0.3 s |
    | A later sync (median) | 6.7 s | — |
    | First sign-in download | 39 s | — |

    Goal Detail, choosing an activity and Create Session weren't reached in the baseline run (the test tapped an off-screen goal; fixed).
  - **Cause, measured.** The 1,095 session records are 35 MB (about 32 KB each, with their activities, sets and metrics inside). One read of all sessions takes 3.3 s. The header reads all sessions to show "SESSION IN PROGRESS", and so do Goals, Session Detail, Notes and Create Session. The table-wide observation re-runs these reads on every write.
  - **Step 3 order, from this:**
    1. Index columns for sessions (start, end, running) and small summaries, so the header, lists and notes never decode whole sessions.
    2. Session Detail reads its session by id.
    3. Per-type observation.
    4. A `DatabasePool` for concurrent reads.
    5. Paged session lists.
- **2026-12-02, step 3: the data layer (first pass).**
  - **What changed:**
    - **Indexed fields on records** (migration v2): `sort_key`, `open`, `kind` and a session `summary`, which keeps each session's own fields plus a slim activity list of definition, linked goals and deleted, with no sets or sections.
    - **Per-type observation:** `record_versions` is bumped by triggers, so an observation re-reads only when its type (in its root) changes.
    - **`DatabasePool` on disk.**
    - **One `Query`** for every read: ids, open, kind, summaries, newest first, limit. Queued changes still lay over correctly.
  - **Who reads what now:**

    | Reader | Reads |
    |---|---|
    | Header | open sessions |
    | Session Detail | its own session, plus open summaries |
    | Create Session | starts on the phone first; open summaries plus the latest 30 quick sessions |
    | Notes | summaries, plus whole sessions only where activity notes point |
    | Sessions page | summaries for the list, filters and heatmap; whole only for the shown page |

  - **Results** (Release, simulator, large seed; median; budget in brackets):

    | Measure | Before | Now |
    |---|---|---|
    | Goals | 4.6 s | 1.3 s (0.3 s) |
    | Sessions | 11.4 s | 1.7 s (0.3 s) |
    | Notes | 11.8 s | 2.7 s (0.3 s) |
    | Programs | 4.1 s | 0.95 s (0.3 s) |
    | Session Detail | 7.9 s | 1.1 s (0.3 s) |
    | Create Session | — | 0.21 s (0.5 s) ✓ |
    | Choosing an activity | — | 0.21 s (0.1 s) |
    | A later sync | 6.7 s | 0.41 s |
    | Reads while idle | — | none ✓ |

  - **Left:**
    - Pages re-read whole tables on every visit, because every visit builds a new page model. Fix: keep page models between switches (P3 app shell) and cache decoded records.
    - The notes timeline reads all 2,000 notes.
    - The test's Goal Detail and card taps still miss; that's the test, not the app.
- **2026-12-02, step 4: the app shell (first pass).**
  - **What changed:**
    - Header tabs swap the main page in place, with no slide; the transaction and UIKit animations are off for that change.
    - Main-page models are kept for the fractal's session (`PageModels`), their reads running while away.
    - Sessions and Notes draw their grid on the whole page from the first frame.
    - The web's loading states (`FGLoadingState`) on Goals, Sessions and Notes.
    - Completed colours follow preferences and synced levels.
  - **Tab switches:** Notes 0.30 s, Sessions 0.68 s, Goals 0.74 s (budget 0.1 s). The data is ready, but the page's views rebuild: the 300-goal tree's layout and the session cards.
  - **Next:**
    - lay out the goal tree once, off the main thread, and keep it;
    - keep page views (not only models) between switches;
    - make the cards' content cheaper.
- **2026-12-02, speed pass 2 (push to 70%).**
  - **What changed:**
    - Visited main pages stay mounted (`MainPages`); header tabs switch in place.
    - Tree positions are cached on the model; the hierarchy's node frames are gathered in one preference pass.
    - Session cards are stored, not rebuilt per redraw.
    - Bursts of reads rebuild once (Goals, Sessions, Notes).
    - Date parsers are shared and parsed strings remembered (`SessionCardContent.parseDate`); day formatters are cached per zone.
  - **Results:**

    | Measure | Before | Now | Budget |
    |---|---|---|---|
    | Tab switches | 0.68–0.74 s | 0.13–0.19 s | 0.1 s |
    | Sessions | 1.66 s | 0.79 s | 0.3 s |
    | Goals | 1.31 s | 1.13 s | 0.3 s |
    | Notes | 2.9 s | 1.24 s | 0.3 s |
    | Programs | 0.91 s | 0.79 s | 0.3 s |
    | Session Detail | 1.12 s | 1.0 s | 0.3 s |
    | Choosing an activity | 0.21 s | 0.099 s ✓ | 0.1 s |
    | Goal Detail by link (includes building Goals) | — | 1.5 s | 0.2 s |
- **2026-12-02, Session Detail goal scoping and consolidation.**
  - **Goal scoping (P4.3):**
    - the side pane's goal icons say "Scope activities to …" or "Clear activity scope for …" (`toggleGoalScope`, which reads `goals/{id}/activities` and `instance-linked-activities`);
    - add-activity is the shared `FGActivitySelector`, narrowed to the scope, with the scope banner (Clear scope, Retry) and auto-linking of activities that one-off links offer;
    - the selected card shows the goal-link control;
    - "Link to goals…" and its deviation are gone.
  - **Session Detail's five system menus** are now the web's dropdown (circuit options, note options, the composer's attach menu) or the shared select (the Progress activity select, predefined metric values).
  - **The time-adjust panel** is anchored on the ± (the web's `useAnchoredPortalPosition`, 6 pt gap): x off by 1 (was 29).
  - **27 hand-styled texts → FGText.**
  - **Ratchets:** reuse 1,194 → 1,144, literals 1,240 → 1,223.
  - **Fresh 8013, iPhone 17 Pro:** frames 82/100, contents 10/50; journeys pass.
- **2026-12-02, speed pass 3 and Session Detail to the web's screen.**
  - **Speed:**
    - decoded rows are cached by stored row, so a re-read decodes only what changed (whole sessions aren't kept);
    - Mirror migration v3 adds an indexed `session_id` for notes, and Session Detail reads only its own notes (`Mirror.Query.sessionId`, with a test);
    - `goals.rebuild` is timed: about 2 ms on the large seed, so the Goals page's open time is rendering.
    - The speed run this pass was taken under build load and isn't recorded; rerun on an idle machine.
  - **The screen itself is measured:** new recipes `session.card` (the chosen card, `data-parity-surface="card"`), `session.tag-picker`, `session.notes` and `session.progress`. The web runner now measures a checkbox or radio inside a label as its label.
  - **Session Detail rebuilt to the web's specs:**
    - **card:** success-tinted selection and set rows; the pencil, ··· and "+ Tag" inline after the name; the section title at xl;
    - **tag picker:** the anchored popover (families, search, Edit / Archive / Delete); tag chips as `.choice.selected`;
    - **notes:** NoteCard flat rows; the NoteQuickAdd box; the attach menu, with the new `CloudMediaPicker` (CloudMediaDialog); the notes panel's heading, and its composer at the pane's foot;
    - **side pane:** the header and "adjust scope", the details toggle and its spacing; the hierarchy's "+" only on the chosen goal;
    - **progress:** the selector, the chart card, the scatter's points and axes, the caption, the compare modes, and past sessions without links.
  - **`touchArea`:** small controls keep a finger's reach without growing their accessibility frame.
  - **Web:**
    - legacy tokens (`--text-tertiary`, `--bg-secondary` and others) in the session hierarchy, hierarchy list and sync indicator;
    - the card's activity name and set numbers are now buttons for the keyboard and assistive technology.
  - **Ratchets:** reuse 1,093, literals 1,183.
  - **8015 (showcase), iPhone 17 Pro:** frames 98/108, contents 16/54; Session Detail frames 6 of 9; journeys and web tests pass.
- **2026-12-04, dogfood round 3** (`planning/iphone-dogfood-round-3-2026-12-04.md`).
  - **Add-activity crash:** the cause was an unmeasured spec. Spec lookup is now safe in Release, with `SpecCoverageTests` and an unmeasured `.fg` check in `check-native-reuse.mjs`. Two more latent crashes of the same kind are fixed.
  - **Header fractal switch** fixed (`MainPages` identity per fractal); the grid is behind Session Detail.
  - **Selection screen:** rebuilt from the web's CSS.
  - **SMART:** `FractalDomain/SmartGoals` (the web's isSMART) everywhere. AnimatedGoalIcon's per-shape animations are ported.
  - **Last opened fractal:** an observed value on `AppModel`.
  - **No push animation** into Goals (`swapPage`).
  - **Xcode 27.2 / iOS 27.2:** UI tests and device installs run with Xcode 27.2. The `FractalFeaturesTests` dependency is declared. `device-install.sh` handles devicectl without `reality`. Header-scroll and journeys are robust to iOS 27.
  - **Journeys:** 12 of 12 pass on iOS 27.2, including the new add-activity and fractal-switch journeys.
