# iPhone parity with mobile web

The iPhone app matches mobile web screen by screen (ADR 0006): each native screen has the same features,
concepts and modes as the mobile-web screen it replaces, and nothing mobile web lacks. A screen not yet
native is the mobile web build inside the app, so the app is complete from the first build.

Features are judged against the web screen, and so is the look: `apple/scripts/parity-capture.sh` captures
mobile web and the app on the same seeded account at the same size for side-by-side comparison.

`node apple/scripts/check-parity.mjs` (CI) fails when a route in `client/src/FractalRoutes.jsx` or a surface
in `client/e2e/sweep/manifest.js` has no row here, when a row names one that no longer exists, or when a
screen marked **native** has an unticked feature.

Statuses: **native** (every feature below is ticked; for a screen in the catalogue's `stateScope`, every
component under it matched and verified and every state covered, which `check-parity` checks), **in progress**
(native, some features still embedded or missing, or not yet shown to match), **web** (the embedded mobile web, for now), **web only** (stays the web: not part of
the signed-in phone app, or admin).

## Components and the process for parity work

Screens are tracked below; **components** are tracked in `apple/components.catalog.json`: every web component
file, its layer (primitive, composite, feature, overlay, screen), the iPhone type that matches it, its status
and what the iPhone last matched (planning/iphone-component-parity-system-2026-11-30.md).

- `npm run parity:catalog` (in `client/`) updates the catalogue after web components change; review new entries.
- `node apple/scripts/check-components.mjs` (CI) fails on an uncatalogued component, a broken native
  reference, or a new gap not in `apple/parity-backlog.json` (which only shrinks: `--update-backlog`).
- `npm run parity:behind` lists where the iPhone is behind: web changes since it matched, and what's missing.
  `-- --since origin/main` shows what one branch puts behind.
- `node client/scripts/catalog-components.mjs --screen /:rootId/goals` prints a screen's component tree.
- **Specs, measured from the web:** `client/src/gallery/specimens.jsx` lists every primitive in each
  variant, size and state. `npm run parity:specs` (in `client/`) opens that gallery (`client/gallery.html`,
  dev server only, never in production builds) at 390pt, 3× and touch, in light and dark. It records each
  specimen's computed size, padding, type, radius and colours (by token name) in
  `tests/fixtures/component_specs.json`, generates `FractalDesign/ComponentSpecs.swift` from it (e.g.
  `ComponentSpecs.buttonSecondarySm.root.padding`), and refreshes the catalogue's `gallery` lists. Add
  `--shots <dir>` to `extract-component-specs.mjs` for each specimen's screenshot. The check warns when a web change
  leaves the specs stale; Apple CI (`--strict`) fails.
- **Primitives:** `FractalUI/Primitives` draws each web primitive from its spec: `FGButtonStyle` (`.fg`),
  `FGIconButtonStyle` (`.fgIcon`), `FGHeaderButtonStyle` (`.fgHeader`), `FGBadge`, `FGSwitchStyle`,
  `FGCheckboxStyle`, `FGTextField`, `FGToggleTabs`, `FGCard`, `FGSelectableCard`, `FGEmptyState`, `FGText`,
  `FGHeading`, `FGIcon` (the web's own icon paths, `WebIcons`), `FGSpinner`, `FGLoadingState`,
  `FGStatusState`, `FGSelect`, `FGModalBody`, `FGModalFooter`, `FGStepContainer`, `FGMetaField`,
  `FGSectionHeader`, `FGSidePaneHeader`, `FGPageHeader`, `FGMobilePageFooter`, `FGSheetHandle`,
  `FGActionToast`, `FGSmartBadge`, `FGGoalNameBadge`, `FGTagChipPicker`, `FGRadioStyle`, `FGLinkText`,
  `FGProgramName`, `FGPanningText`, and `FGSpecButtonStyle` (`.fgDelete`, `.fgAddItem`, `.fgSidePane`). `specFrame` and
  `specText` apply a measured box: border-box insets, the web's line height, opacity composited as one layer.
  Space parts by where the web put them (`SpecBox.space(to:)`), never by subtracting heights. Text weights are
  as rendered: the app loads DM Sans at 400–600, so a declared 700 draws at 600.
- **Overlays:** `.fgModal` presents `WebModal` as the web's Modal on a phone (a card 8pt from the edges over
  the backdrop by default, sized to its content; `widthShare`/`maxHeightShare` for modals whose CSS sizes
  them). `.fgDropdown` anchors a menu like the web's portal dropdowns (no arrow). Bottom sheets use the
  measured ResponsiveSidePane panel.
- **Surface recipes:** `tests/fixtures/surface_recipes.json` opens each overlay by role and accessible name, so
  both platforms must share those names. `npm run parity:surfaces` runs them on mobile web
  (`surface-recipes.mjs`, at the iPhone's safe area) and in the app (`apple/scripts/surface-capture.sh`,
  `SurfaceRecipeTests`), then `surface-diff.mjs` compares each panel's frame (within 2pt). Web overlays mark
  their root `data-parity-surface="modal|sheet|dropdown"`; native ones `.paritySurface(...)`, in UI tests only.
- **Hand-set sizes:** `apple/scripts/check-native-literals.mjs` (CI) counts literal font sizes, paddings,
  spacings, radii, frames, colours and named numeric constants per FractalUI screen file; budgets
  (`apple/literal-budget.json`) only fall. Use a primitive, ComponentSpecs or a token instead. A named
  constant counts unless its line cites the web rule it copies (`// web: <path> .selector`, path checked).
- **Sizes from a screen's own CSS:** reference `WebCSS.<Module>.<rule>.<property>` (for example
  `WebCSS.ActivityBuilder.formGrid.gap`) and run `node apple/scripts/generate-web-css.mjs`. It reads the rule
  from the module named in `apple/web-css.json`, as it applies at phone width (media queries, tokens, rem), and
  writes `FractalDesign/WebCSS.swift`; CI checks it's current. Prefer this to copying a number by hand.
- **What an overlay holds:** `parity:surfaces` also lists each overlay's headings, buttons, fields and toggles by
  accessible name on both platforms and reports what's missing, extra or moved more than 4pt.
- **Signed in once:** audits reuse one session. Browser runs share the sweep's saved state
  (`client/scripts/lib/showcaseSession.mjs`); UI tests keep theirs in a file (`FileCredentialStore`) and can
  open straight at a page (`XCUIApplication.showcase(start: "/<root>/programs")`, `FRACTAL_UI_START`).
- **States, not just screens:** `node client/scripts/parity-states.mjs <component>` (or `--screen <route or
  component>`) lists what a web component can show beyond its resting look, read from its source: content shown
  on a condition, classes and attributes switched by state, its CSS's state rules (`:focus-within`,
  `[aria-pressed]`, `:disabled`…), animations and announced messages. `:hover` and keyboard focus rings are
  recorded as `n/a-touch`. For components in the catalogue's `stateScope` each state is listed in its entry,
  with the recipe checkpoints that show it (`coveredBy`); a state no checkpoint shows needs a decision in
  `stateDecisions` (`n/a-touch`, `n/a-phone` with a reason, or an approved `deviation`), and `check-components`
  fails on a new uncovered one. Outside the scope, each component's uncovered states only fall
  (`stateDebt` in the backlog).
- **Recipes that interact:** besides `tap`, steps `press`, `type`, `clear`, `focus`, `blur`, `toggle`, `select`
  and `scroll`, and `checkpoint`, which records what's open at that moment as `<id>#<name>` and names the
  states it shows (`"states": ["programs/days/ProgramDaysNavigator#*compare*"]`). `surface: "region"` measures a
  marked part of a page (`data-parity-region` / `.parityRegion(...)`), `surface: "page"` the whole screen.
  The vocabulary is in the recipes file.
- **Paint:** `surface-diff.mjs` checks each part that sits where the web's does for its fill and its ink
  (`client/scripts/lib/paint.mjs`): a label drawn invisibly, a selection without its highlight or a hint in
  the wrong colour fails, which frames and names alone can't see. Each surface's pixels are scored; scores and
  paint differences are a ratchet (`apple/surface-scores.json`, `--update` records them).
- **Measured against the web:** `npm run parity:diff` captures the web gallery and the iPhone's
  (`FractalUI/Gallery`, the app launched with `--gallery`), then `component-diff.mjs` compares each specimen:
  size within 1pt and at least 93% of pixels the same, in light and dark. Scores are a ratchet
  (`apple/component-scores.json`, Apple CI fails on a drop); `-- --update` records them and stamps components
  whose specimens all pass as `matched` and verified. `npm run parity:report` writes the side-by-side page
  (`apple/.build/gallery/report.html`).

- **The cross-platform gate:** `check-components.mjs --since origin/main` (CI on pull requests, pre-push) fails when
  the branch changes a web component or a ported web module (one a Swift file cites, such as `sessionTime.js`) and
  the iPhone doesn't follow. A component follows when its `verified.webHash` matches today's: stamp it with
  `node client/scripts/parity-stamp.mjs <id>` after checking it side by side. A module follows when its Swift port
  changes too. Otherwise, acknowledge that fingerprint in `apple/parity-pending.json` (`pending` with a reason and
  an issue, which fails nightly after 14 days, or `no-visible-change`). `check-api-coverage.mjs` holds API routes
  to the same rule.

Before building or changing an iPhone screen or overlay:

1. Print its component tree and its states (`parity-states.mjs --screen …`); add the data variants its states
   need to the seed (`apple/scripts/parity-extras.mjs`: empty, completed, overdue…). Then write its recipes on
   the web first: one per flow, a checkpoint at each state, naming the states it shows. The recipes are the
   screen's definition. Build from the iPhone equivalents the catalogue names. A missing primitive
   is added first, as its own reusable view, never drawn inline in a screen. It gets a gallery specimen,
   and takes its sizes and colours from `ComponentSpecs`, not literals.
2. Mark each iPhone view with the web component it matches: `/// @web atoms/Button` (or the existing
   `/// components/….jsx` doc comment); set the entry's `native` and `status`.
3. For a primitive, add its specimen to the iPhone gallery and run `npm run parity:diff`; no score may drop.
   For an overlay (modal, sheet, dropdown), add a recipe to `tests/fixtures/surface_recipes.json` and run
   `npm run parity:surfaces`. Present modals with `.fgModal` (card, sheet or fullscreen, as the web's
   `mobilePresentation`), never `.sheet`; anchored menus with `.fgDropdown`, never `.popover`.
   For a screen, check it side by side (`apple/scripts/parity-capture.sh`). Then run `check-components` and
   `check-parity`.
4. Another agent reviews the screen against the web before it goes on the phone; each thing they find becomes
   a recipe checkpoint before it's fixed. A dogfood finding records which layer should have caught it (state,
   paint, region, transient, journey): one that keeps recurring is a gap in these tools, not just in the screen.
5. iPhone-only improvements come after the baseline matches: declare them in the entry's `enhancements`
   (`affordance` freely, `deviation` only approved).

## Routes

| Route | Status | Screen |
|---|---|---|
| `/:rootId/goals` | in progress | Goals |
| `/:rootId/programs` | in progress | Programs |
| `/:rootId/programs/:programId` | in progress | Programs |
| `/:rootId/programs/:programId/blocks` | in progress | Programs |
| `/:rootId/sessions` | native | Sessions |
| `/:rootId/analytics` | in progress | Analytics |
| `/:rootId/notes` | native | Notes |
| `/:rootId/logs` | web only | Logs (admin) |
| `/admin` (support sessions) | web only | Admin: viewing another account (`client/src/support/`) |
| `/:rootId/session/:sessionId` | native | Session Detail |
| `/:rootId/create-session` | in progress | Create Session |
| `/:rootId/manage-session-templates` | in progress | Templates |
| `/:rootId/manage-activities` | in progress | Activities |

## Surfaces

| Surface | Status | Screen |
|---|---|---|
| `landing` | web only | Landing page |
| `landing-waitlist` | web only | Landing page |
| `demo-goals` | web only | Live demo |
| `demo-session` | web only | Live demo |
| `demo-signup` | web only | Live demo |
| `auth-login` | in progress | Sign in |
| `selection` | in progress | Selection |
| `goals` | in progress | Goals |
| `goal-detail` | in progress | Goals |
| `goal-detail-completed` | in progress | Goals |
| `sessions` | native | Sessions |
| `quick-session-modal` | native | Session Detail |
| `session-detail` | native | Session Detail |
| `create-session` | in progress | Create Session |
| `create-session-quick` | in progress | Create Session |
| `create-session-quick-selector` | in progress | Create Session |
| `programs` | in progress | Programs |
| `program-calendar` | in progress | Programs |
| `analytics` | in progress | Analytics |
| `notes` | native | Notes |
| `logs` | web only | Logs (admin) |
| `manage-activities` | in progress | Activities |
| `manage-templates` | in progress | Templates |
| `flowtree-edge-stats` | in progress | Goals |
| `flowtree-replay-bar` | in progress | Goals |
| `goal-create-sequence` | in progress | Goals |
| `session-options-update-template` | in progress | Session Detail |
| `template-builder` | in progress | Templates |

## Screens

### Sign in

From `components/modals/AuthModal.jsx`.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Log in with username or email and password; the same required-field errors
- [x] Forgot password: asks for the email above, sends the reset link, the same messages
- [x] Sign up with username, email, invite key and password; at least 8 characters
- [x] The 16+ and Terms and Privacy consent, required, recorded against the bundled document versions
- [x] Straight in after signing up; "Account created! Please log in." when that fails
- [x] "You're offline. Connect to log in / create an account."; the same wording for network, timeout and server errors
- [x] Stays signed in on this device (the app has no "Remember me": it always remembers, in the Keychain)
- [x] An invite link (`?invite_key=&email=`) opens sign-up filled in
- [x] Reset password from the emailed link (`/reset-password`)

### Selection

From `pages/Selection.jsx`, at phone width.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Header logo in the top fractal's level shape and colours (the last opened, else the highest level's SMART goal), with "FRACTAL GOALS" over it
- [x] Welcome, username; SETTINGS and LOGOUT; ADMIN for admins
- [x] A card per fractal: name, level name, level icon (SMART or not), created date; opening it remembers it
- [x] Delete a fractal, confirmed by typing "delete" (online, as on the web)
- [x] Works offline from the phone's copy (levels included)
- [x] New Fractal opens the goal form natively
- [x] The SMART header icon animates when Settings → Appearance turns animated icons on

### Goals

From `pages/FractalGoals.jsx`, `FlowTree.jsx` and `components/flowTree/` at phone width.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Hierarchy mode, phones' default: the web's positions (28 pt per level, 84 pt per row)
- [x] Hierarchy mode drawn as the web draws it: fitted to the screen below the options bar, pinch and pan, step connectors, coloured by recent practice (blue, from the server's evidence, kept for offline) and completion
- [x] The options bar ("HIERARCHY VIEW" / "TREE VIEW"): drawn as the web's, the mode toggles native, and "+" expands the native view options panel
- [x] "+ Add Child Goal" / "+ Add Immediate Goal" under each open goal: shown; opens the native goal form directly in child-create mode
- [x] Children in the server's order, then the level's `sort_children_by`, sequenced siblings together with step numbers
- [x] Each goal's level icon and colours (SMART or not); completed goals in the completion colour with their date
- [x] "Age" and the due date, coloured soon and overdue, in the user's timezone
- [x] The mobile header as the web's: the fractal switcher, the session action (+ ADD SESSION, or the session in progress or paused), the five sections with the current one underlined, Settings and Exit
- [x] Works offline from the phone's copy
- [x] Tree mode: the web's layout ported (`TreeLayout`, pinned to the web's positions by `tests/fixtures/flow_tree_layout_cases.json`), straight edges between icons, active branches glowing with the dashed flow to the root, fitted to the screen, pinch and pan
- [x] Switching between hierarchy and tree, kept per device as the web keeps it
- [x] The view options (hide completed, hide or fade inactive goals) and saved surface layouts
- [x] Goal Detail natively (pass 1): the panel edged in the goal's colour, its header (icon, name, SMART letters, Active / Inactive / Paused by practice, created, due or completed, age), the tabs
- [x] Goal Detail's Details tab: the description, associated programs, Analytics, how the goal completes
- [x] Goal Detail's Notes tab: goal notes, activity instance notes and children's notes as `filter_goal_notes` chooses them, on the notes timeline; adding a goal note (queued, offline too)
- [x] Edit: name, description and due date, sending only what changed (queued, offline too)
- [x] Full edit and create: start and due dates with the soft due-date warnings, review cadence, the completion editor (manual, via children, activity threshold) with `goal_condition_validation_cases.json`; "+ Add …" with the level picker (create queued, offline too)
- [x] Complete and uncomplete with the completion note and begin-next / pause-next; Options: copy, pause, move, sequence, convert level, delete with typed confirmation (online, as on the web)
- [x] Timeline tab: the heatmap with milestones and pauses, day detail, the paged evidence feed, "include children"
- [x] Activities tab: counts, groups with link switches, direct and inherited activities, remove with the web's rules, the parent-inheritance checkbox, "+ Associate Activities"
- [x] Completion: the threshold's sentence, live progress, "already meets this", child icons; the completion note card; the review prompt, banner and form
- [x] Charts carousel: add, remove, the threshold chart drawn natively; saved views about one activity drawn natively
- [x] Saved goal and session Analytics views on a goal (open directly in native Analytics on that view)
- [x] The Activities picker's group selection and inline group create; creating an activity natively from it
- [x] Description media, the expanded chart, setting a goal from a chart, editing a past review
- [x] Goal links from Sessions and Notes (`/goals?goal=`) open native Goal Detail
- [x] Adding a child goal from the tree
- [x] Creating a goal in the web's four steps (Details, Activities, Completion, Sequence), saved with its links and sequence as one queued change (offline too); a refused field opens its step; the discard prompt; the form's rules from `goal_create_rule_cases.json`, `goal_create_sequence_cases.json` and `goal_smart_draft_cases.json`. Recipes `goals.create.*`
- [x] Deleting a goal: totals and names from the server's preview, not offered on the root, Undo in the toast. Recipes `goals.detail.delete*`
- [ ] The "Outside program" badge on goals in the sequence views
- [x] Scoping to a program
- [x] ASK AI in the header, when the agent is on
- [x] Time split: each edge's share of its siblings' activity time (GoalTimeStats, `flow_tree_time_stats_cases.json`), "Show time split" / "Time split over all time"
- [x] Edge details: tap an edge or its share for the child's time, share and last activity (FlowTreeEdgeStatsCard in `.fgDropdown`)
- [x] Activities tab: "Logged one-off" (one-off links on the goal and its descendants), captions naming the child and group, "Inherited" groups, saves sending link rows only (`goal_activity_sources_cases.json`)

### Sessions

From `pages/Sessions.jsx` and `components/sessions/` at phone width.

- [x] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh`, light and dark, 390 and 440 pt
- [x] The default query: the last 90 days, newest first, ten at a time with "Showing N of M sessions" and Load More
- [x] Manage Session Templates and Manage Activities, in a row that scrolls sideways (they open the web)
- [x] Every session as its full card (SessionCardExpanded): template badge or name, status, program, start, end, last modified and duration in the user's timezone
- [x] "Completed in Session": the goals reached, by level then name, in the completed colour; each opens the goal (on the web)
- [x] Sections with their times (worked, else planned), each activity's group, average, time and tags
- [x] Sets with their values, splits side by side, per-set yields and the totals rail (yield, best set, totals), with the change from last time, as `utils/progressAggregations.js`
- [x] Single values, circuits with their rounds, quick sessions' activities, session notes
- [x] Tapping a card selects it; the name opens the session natively (Session Detail), a quick session too
- [x] Deleting a session: the same confirmation, counting its notes; online only, as on the web
- [x] Works offline from the phone's copy (deleting needs a connection)
- [x] Show Filters opens the query pane as the web's bottom sheet (backdrop, drag the handle down, Hide), with "10 of 15 sessions · last 90 days" and Reset Filters
- [x] The heatmap (sessions or minutes per day across the range), choosing a day from it, "Show all days"
- [x] Time range presets and a custom range; duration greater or less than; sort by session date or last modified, newest or oldest first
- [x] The query applied to the phone's copy as `services/session_filters.py` applies it, offline too: the range in the user's timezone, duration, activities, and goals via their activities (own, groups and subgroups, descendants, an inheriting parent's) or direct links
- [x] Filter By Activity and Filter By Goal pickers: search, select all of a group, hide completed goals, Clear, Cancel, Apply
- [x] The goal picker's ancestor and descendant arrows, and its connector lines
- [x] The query kept across navigation, so it survives leaving and coming back
- [x] Wide layouts (768 pt and up: the sections side by side, the filters pane beside the list)

### Notes

From `pages/Notes.jsx` and `components/notes/` at phone width.

- [x] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh`, light and dark, 390 and 440 pt
- [x] The timeline: one rail through the days ("Today ·", "Yesterday ·" in the user's timezone), 25 notes at a time with Load more
- [x] A session's notes under its template badge and node, on a bracket in its colour, with the count; notes on one activity under a lightning node, several under one header
- [x] Notes outside a session on their goal's icon (the completed colour once done), an activity's or a program's node
- [x] Each note's heading (goal name, "Goal Completion:", "Goal Review:" with its status, program and date in their colours, set), its kind, its pin label, context badges, time and markdown text; a review's answers
- [x] The context line: a goal's path, the set's values, "Open session / goal / program", the activity's recorded sets with the noted one marked, the plan's note
- [x] The display context the server adds (`serialize_note_display`, `note_display_context.py`) worked out from the phone's copy, so it reads the same offline
- [x] "···": edit inline and delete (queued, offline too), pin to or unpin from next time (online, as on the web)
- [x] The count stays for VoiceOver in the page header, hidden visually as on the web
- [x] Show Filters opens the filter sheet ("N notes shown", Reset Filters, Hide), as on Sessions
- [x] The heatmap (notes per day from the first match to today), choosing a day, "Show all days"
- [x] Search (every word or "quoted phrase", in the text or an attachment's name), committed once typing pauses
- [x] Saved filters: choose several (a note must match all), create one from the search, edit and delete it (online, kept for offline); its keyword conditions (contains, or equals a whole word), match all or any, categories and links
- [x] Categories (Goals, Sessions, Programs), and the activity and goal pickers
- [x] The query applied to the phone's copy as `note_filter_spec.py` and `note_feed.py` apply it, offline too
- [x] The query kept across navigation, so it survives leaving and coming back
- [x] Opening a goal note's goal and a review's form natively
- [x] Media attachments and video embeds; attaching pictures, video or audio
- [x] Wide layouts (768 pt and up: the filters pane beside the feed)

### Session Detail

From `pages/SessionDetail.jsx`, `components/sessionDetail/` and `components/circuits/` at phone width.

- [x] Looks like mobile web: matches it side by side (390 pt light and dark, 440 pt light): sections, activity cards, the dock, the Details sheet
- [x] Every write queued as `useOfflineSessionWrites` queues it (`SessionOps`, `CircuitOps`), offline too, checked against `tests/fixtures/session_op_cases.json` exported from the web's own `sessionOps.js` and `circuitOps.js`
- [x] Sections with live durations and averages; reorder; "+ Add Activity" and circuits
- [x] Activity cards: order rail, start/stop/duration with the ± adjuster, Start/Reset/Complete, countdowns, sets and single metrics, ± math keys, copy-down, yields and changes, totals, "···" (duplicate, clear, link to goals, delete), tags on the instance and sets
- [x] Activity notes with attachments, pinning to next time, notes carried in from earlier sessions
- [x] Circuits: timer, rounds, member metrics, copy-down, add/remove round, run and round tags, delete
- [x] Details: session info (start/end editable), complete, Options (pause/resume, save as template, duplicate, delete), goal hierarchy with the web's connectors, session notes
- [x] Progress: activity picker, comparison choices, the chart (scatter or trends), past sessions
- [x] The sync indicator (pending and rejected changes, their review; retry now, finish the other session)
- [x] The quick session workspace (title, start and last modified, Complete, its activities; no dock)
- [x] Plan chips and planned values on activity cards (`ActivityPlanNote`, `PlannedValueChip`)
- [x] Predefined metric values as a picker; editing a note; note templates
- [x] The goal hierarchy's "adjust scope" and sub-goal create (opening a goal opens its native detail)
- [x] Progress: "Specific tags" picker, chart settings (`instance.progress-chart`), goal lines, the expanded chart
- [x] Circuits: member tags, round notes, duplicate, editing the definition; creating activity or circuit definitions natively
- [x] Sheets and pickers styled as the web's modals

### Programs

From `pages/ProgramCalendarPage.jsx` and `components/programs/` at phone width.

- [x] Looks like mobile web: the month calendar matches side by side (390 pt light and dark, 440 pt light)
- [x] The calendar from `calendar-feed`, a month per request, kept for offline: program and block tints at the web's weights, block and program labels, session chips, ✓ ✗ ☾ ○ marks, today, six weeks; Continuous
- [x] Select Days with the bulk status bar, "+ Add Block" and "Plan event…"
- [x] The day sheet from the day read model: status, schedule / unschedule / move, session credit, date notes
- [x] Program Options: edit, delete, duplicate, plan an event, create, other programs, program goals; the program, block, day (with activity conditions) and event forms (online, as on the web)
- [x] The Days view: default day, empty states, the plan editor (items, planned sets and values, notes, save, reset, pull changes, load)
- [x] Program links (`/programs/{id}`) open Programs on that program; goal links (`/goals?goal=`) open native Goal Detail
- [x] The overview metrics (adherence, streaks) and the Goals tab of the sheet; streak decorations, goal deadlines and calendar periods on the calendar
- [x] Days view: day reorder and duplicate, the compare column and copying a plan across, plan item tags, circuit plans (rounds)
- [x] Weekday and date conflicts in the day form ("Taken by …"); the web's colour palette for blocks
- [x] Forms and sheets styled as the web's modals
- [ ] On the evidence: every `programs/*` component matched and verified, and every state covered by a recipe checkpoint (`node client/scripts/parity-states.mjs --screen pages/ProgramCalendarPage`), light and dark, 390 and 440 pt

### Settings

From `components/modals/SettingsModal.jsx` (MobileSettings) and `components/settings/` at phone width.
Opened from the header's SETTINGS and the fractal list's, on General as on the web; `?settings=` links open
it at that section.

- [x] Looks like mobile web: the modal header, the section list with summaries and legal links, "All settings" back, sections and rows (390 pt light)
- [x] General: this device's timezone or a chosen one (per device, as the web keeps it); theme System, Light, Dark or Scheduled with its times, kept on the account and followed app-wide; animated icons; this fractal's active goal window, progress comparisons and how changes show
- [x] Account: plan and usage meters, password, email, signed-in devices and signing out of one or all, data download, account deletion and cancelling it
- [x] Cloud Storage: each provider's state, Connect through the system sign-in window, Disconnect, where new uploads go, the limits
- [x] Usage counted from chosen fractals (the web's "Count from" picker)
- [x] Goal Characteristics, AI Connections, Getting Started and Sync review natively
- [ ] Captures in dark and at 440 pt

### Activities

From `pages/ManageActivities.jsx`, `components/ActivityBuilder.jsx`, `components/circuits/` and the metrics
and tags modals at phone width.

- [x] Looks like mobile web: the toolbar row (Activities | Activity Circuits, search, collapse all, Manage Metrics, Manage Tags, + Create) and the activity cards match side by side (390 pt light)
- [x] The catalogue: groups nested as on the web, search that keeps a matching group's contents and a matching item's groups (useManageActivitiesCatalogue), ungrouped items, empty states; usage per activity (instances, last used, average)
- [x] The activity builder: name, description, group (its goals added), linked goals, sets, splits, metrics (up to three, from the fractal's metrics or new; best set, multiplicative, progress), how changes show; duplicate; the removed-metrics warning; delete
- [x] Groups: create, edit (parent, linked goals), delete, move top-level groups up and down
- [x] Circuits: the list, the builder (activities in order), duplicate, delete
- [x] Manage Metrics (create, copy, edit, delete) and Manage Tags (tags by family; create, rename, recolour, archive, restore; families)
- [x] Moving an activity to another group (the web drags it; here the card's press-and-hold menu, or the builder's group field)
- [x] Tag merges, reordering and impact; metric input types
- [ ] Captures in dark and at 440 pt

### Templates

From `pages/CreateSessionTemplate.jsx` and `components/modals/TemplateBuilderModal.jsx` at phone width.

- [x] Looks like mobile web: Sort, + Create Template, the template card (badge, Active Program, average, sections, activities, Duplicate, Archive, Delete) side by side (390 pt light)
- [x] Sorting as the web (recently used, recently updated, most used, name), archived templates folded away, archive and reactivate, delete
- [x] The builder: name, description, colour with the badge preview, total duration; sections (name, minutes, the group "+ Add Activity" opens in) added, edited, reordered and removed; activities and circuits added, reordered and removed; plans kept
- [x] Creating and editing are queued as the web queues them (`record.template.create` / `update` with `expected_revision`), so they work offline
- [x] Editing an item's plan in the template builder (TemplateItemPlanEditor); creating a circuit from the builder
- [ ] Captures in dark and at 440 pt

### Analytics

From `pages/Analytics.jsx` and `components/analytics/` at phone width: one chart window.

- [x] Looks like mobile web: the view name, Save and Saved Analytics, the window with home and back, category and chart cards, Session Summary matching the web's figures side by side (390 pt light)
- [x] Every chart in the registry: Goals (summary, completion timeline, time per goal, completion rate, aging, momentum, stale goals), Sessions (summary, trends, section time, streaks, start and end times, duration histogram), Activities (scatter, activity trends, metric trends, metric progress, group mix), each computed as the web computes it (calendar buckets checked against `chart_grain_cases.json`)
- [x] Saved views: open, save, save as, duplicate, delete; a saved view on a goal opens here
- [x] The filters sheet behind Show Sidebar: time range, goals (with sub-goals and inherited activities), activities, tags (Activities charts), session template and program day, resolved as analyticsGlobalFilters.js resolves them (`analytics_filter_cases.json`) and saved with the view; Reset Filters; the open chart's settings (measure, bucket size, group by, markers, buckets, metric) there as on the web
- [x] Session Trends grouped by session template or program day
- [x] Splitting the window into several charts (dashboards) and each chart's own filters; annotations and setting goals from a chart; the query console
- [ ] Captures in dark and at 440 pt

### Shared checks

- [x] Shared fixtures the ports run against: `prescription_cases.json`, `goal_condition_series_cases.json`, `goal_timeline_entry_cases.json`, `program_duplication_cases.json` (written by `client/scripts/export-shared-model-cases.mjs`), with `chart_grain_cases.json` and the earlier ones
- [x] XCUITest journeys against the test server (`apple/App/UITests/JourneyTests.swift`): complete and uncomplete a goal; add a child goal offline, then reconnect; run a session offline, then reconnect; mark a program day complete; start a session from a template; start one offline, then reconnect; log a quick session offline, then reconnect

### Create Session

From `pages/CreateSession.jsx` and `components/createSession/` at phone width.

- [x] Looks like mobile web: Session Goals, the numbered steps, source cards with the chosen one ticked, template cards (badge, Active Program, sections, average, last used, ✓ Selected), the footer (390 pt light)
- [x] The source shown first as the web chooses it; a program's days for today (`day-options`) and a day's sessions (Required, Optional, Done today); any template
- [x] Starting online creates the session on the server; offline it starts on this phone with every id chosen as the server would (sessionStart.js) and syncs on reconnecting; the payload checked against `create_session_cases.json`
- [x] Quick sessions: add activities (up to 20), values per metric and per set, notes, reorder, remove; completed through the queue (`session.quick.complete`), offline too; recent quick sessions, one per set of activities, repeated with last time's values
- [x] A session already running opens instead, as the web redirects; Session Goals chosen by goal
- [x] A program's previous days, the dated plan chooser (SessionPlanChooser), the program's goal scope toggle, the starter-template empty state, `?activities=` from a program day
- [ ] Captures in dark and at 440 pt

