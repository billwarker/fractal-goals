# iPhone parity, part 2: matching states as well as screens (Settings, New Fractal, Programs)

## Context

The parity system is good at what it measures: primitives (pixel-diffed and ratcheted), overlay frames, and the
accessible names inside overlays. Still, almost every recent commit fixed something it doesn't measure:

| Recent fix | What was wrong | Why the checks missed it |
|---|---|---|
| `41710832` | "Compare two days" label invisible next to the switch | Parts are compared by name and frame, never by paint. A label that is present but invisible passes. |
| `786658eb` | Hints, cascade buttons, selection highlight, keyboard dismissal | All of these appear only after focus or typing. Recipes can only `tap`. |
| `ad66d16c` | Circuit highlighting | A selected state. Nothing enumerates selected states. |
| `56bce842` | Quick-add composer hidden on completed sessions | A data-conditional branch (`completed && …`) that no fixture exercised |
| `f5bebaae`, dogfood rows 25 and 34 | The grid is wrong while a page loads | Transient state. Captures are taken only once the page has settled. |
| dogfood row 36 | Deadlines left-aligned in the Programs sidebar (web: right) | An in-page region. Recipes measure only overlays, and page captures are eyeballed, not scored. |

There are three root causes:
1. **We list features and components, never states.** PARITY.md checklists are feature-level and ticked by the
   agent that built the screen. The catalogue has no idea that `ProgramDaysNavigator` has a compare mode,
   `SessionPlanCard` a selected state, or a field a hint that appears on focus. In the web's Programs folder alone
   there are about 35 conditional renders, about 120 CSS state selectors (`:focus-within`, `[aria-selected]`,
   `[data-*]`) and 18 transitions/keyframes, with 0 state coverage.
2. **Our checks are blind to paint and in-page regions.** `surface-diff.mjs` compares frames and names only.
   Pixel diffing exists only for gallery specimens. Page captures (`parity-capture.sh`, `ParityCaptureTests`)
   are not diffed or scored.
3. **Status gets ahead of the evidence.** PARITY.md marks Programs **native**, yet all 40 `programs/*` catalogue
   entries are `partial` or `missing` and none is `verified`. Each page component is `coveredBy:
   pages/ProgramCalendarPage`, so it is never checked on its own. In the whole catalogue: 65 matched, 262 partial,
   123 missing.

The outcome we want: a web state that exists but has no native check becomes a CI failure, so it no longer
waits for your phone to find it. Then Settings, New Fractal and Programs go through that system.

## Grade: the current parity strategy

| Area | Grade | Evidence |
|---|---|---|
| Primitive specs and pixel diff | **A** | Measured from the web gallery, ratcheted (`component-scores.json`), light and dark |
| Literal, reuse and spec-coverage ratchets | **A−** | They stop hand-set sizes and caught the unmeasured-spec crash class |
| Component catalogue | **B** coverage, **D** honesty | Every web file is listed, but `coveredBy` hides 40 unverified Programs parts; `verified` is almost always null |
| Overlay recipes (56) | **B−** | Frames and names are compared. Recipes can only tap, they don't compare paint, and they can't reach in-page regions. |
| Page captures | **C** | They are captured on both sides but compared by eye. They are taken only once the page settles, and the web list covers only goals, sessions and notes. |
| Interaction states (focus, selected, hint, reveal, compare and edit modes) | **F** | Nothing lists them, so nothing checks them |
| Transient states (loading, empty, error, animation) | **D** | A few were fixed by hand after dogfooding; none is recorded |
| Feature checklists (PARITY.md) | **B−** | Thorough, but self-ticked, feature-level, and ahead of the evidence |
| Dogfood loop | **B** | Each finding gets a guard, but you are the detector |
| Verification independence | **C** | The agent that builds a screen also declares it done |

**Overall: C+.** The foundation is strong, and the gap is specific: states, paint and in-page regions.

## S+ strategy: state-complete parity

### 1. A state inventory taken from the web source (CI-enforced)
- **New `client/scripts/parity-states.mjs`.** It reuses `catalog-components.mjs`'s parser. For each component it lists:
  - conditional JSX (`x && <…>`, ternaries that render elements), with the condition in words;
  - state classes toggled in `className`/`clsx` (`styles.selected`, `isActive`…), plus `aria-selected`,
    `aria-expanded`, `aria-pressed`, `data-state`;
  - CSS state selectors in its module (`:focus`, `:focus-within`, `:active`, `:disabled`, `:checked`,
    `[aria-*]`, `[data-*]`). `:hover` is recorded as `touch: n/a` automatically.
  - transitions and `@keyframes`;
  - hint, error and status text (`aria-live`, `role="alert"`, `*Hint*`/`*error*` classes).
- **Output** goes into each catalogue entry as `states: [{ id, kind, source: "file:line", coveredBy: [recipe#checkpoint] | null, decision: null | "n/a-touch" | "deviation" }]`.
- **`check-components.mjs` gains a state gate.** For a component in an in-scope screen (a new `stateScope`
  list in the catalogue, starting with Settings, Selection/GoalModal-create and Programs), every state needs
  coverage or a decision. Outside the scope it's a ratchet, as `parity-backlog.json` is (uncovered states only
  shrink).
- `parity:behind` also reports **new web states** since the last match, so a web change that adds a hint flags the iPhone.

### 2. Recipes that can interact, checkpoint and reach regions
- **The vocabulary grows** (in `surface_recipes.json`, `surface-recipes.mjs` and native `SurfaceRecipeTests`/`RecipeDriver`):
  - `type {field, text}`, `focus {field}`, `blur`, `clear {field}`;
  - `toggle {name}`, `select {picker, option}`, `longPress {…}`, `scroll {to}`;
  - `fixture {name}`, which picks a seeded data variant (completed, empty, overdue…) from `parity-extras.mjs`;
  - `delay {route}`, which holds a request so the loading state can be captured.
- **`checkpoint: "<name>"`** can appear between steps, so one recipe records several states, for example
  `programs.days#compare-on` or `goal-create#name-typed-hint`.
- **`surface: "region"` with `region: "<name>"`** measures in-page areas the same way as overlays. Web marks
  them `data-parity-region`; native uses `.parityRegion(…)`, in UI tests only, as `.paritySurface` is.

### 3. Paint comparison, not just geometry
- `surface-diff.mjs` gains **paint checks per part**. It samples the screenshot at each matched part's
  frame (fill at the inset centre, the border ring, the dominant text colour), maps each sample to the nearest
  design token, and fails when the tokens differ or ΔE > 3. This catches an invisible label, a missing
  highlight or the wrong hint colour without brittle full-frame pixel matching.
- **A region and surface pixel score:** the same perceptual diff as `component-diff.mjs`, masking dynamic
  text. Scores ratchet in a new `apple/surface-scores.json`.

### 4. Page captures scored, not eyeballed
- One list of captures drives both sides. `parity-web.mjs` reads the same named captures as
  `ParityCaptureTests` (today the web side does only goals, sessions and notes).
- Every capture is diffed, written into `parity:report`'s side-by-side page with a heat overlay, and ratcheted.
- **Load checkpoints:** a capture at first frame, while delayed, and settled. This is how the grid-while-loading
  class of bug gets caught.

### 5. Honest status
- `check-parity.mjs`: a screen can be **native** only when every catalogue component under it is `matched` and
  `verified`, with every state covered. `coveredBy` counts as unverified.
- Programs goes back to **in progress** now, so the baseline is honest.

### 6. Process for each screen, in this order
1. **Inventory.** Run `parity-states.mjs --screen <route>` and print the component tree. Add any missing
   variants to the fixtures (`parity-extras.mjs`).
2. **Walk the web.** Write one recipe per user flow, with checkpoints at every state, then run it on the web
   first. The recipes become the definition of the screen.
3. **Build** from the catalogue's components (the existing rules: primitives, `WebCSS`, no literals, `@web` tags).
4. **Verify:**
   - recipes (frames, parts, paint), page captures, light and dark, 390 and 440;
   - `check-components` (states) and `check-parity`;
   - a Release build on the phone against the real-device checklist.
5. **Cross-review.** The *other* agent reviews the screen against the web with fresh eyes, using only the recipes'
   report plus manual pokes. Every finding becomes a recipe checkpoint before it is fixed.
6. **Retro.** Each dogfood row also records which layer should have caught it (state, paint, region, transient,
   journey). A recurring layer means the tooling needs fixing, not just the screen.

## Split between two agents

File ownership is chosen so that nothing overlaps.

| | **Agent A (me)** | **Agent B** |
|---|---|---|
| Owns | `client/scripts/parity-*`, `surface-*`, `apple/scripts/*`, `SurfaceRecipeTests`/`RecipeDriver`, `ParityCaptureTests`, the catalogue schema, `check-*.mjs`; `FractalUI/Settings/*`, `Selection/*`, `Goals/GoalFormView.swift` | `FractalUI/Programs/*` (`ProgramsView.swift` 1927 lines, `ProgramForms.swift`, `SessionPlanEditor.swift`), Programs fixtures, `programs.*` recipe rows, `programs/*` catalogue entries |
| Shared files | `components.catalog.json`, `surface_recipes.json`, the budgets. Rules: edit only your own area's entries and ids; regenerate budgets after a rebase; don't hand-merge budget files. | The same |

### Phase 0, Agent A (first, about a day; B begins in parallel on B1)
1. Recipe vocabulary, checkpoints and regions on both runners, with one worked example (`settings.modal#theme-dark`).
2. `parity-states.mjs`, plus `states` in the catalogue and the state gate (in-scope only, the ratchet elsewhere).
3. Paint checks in `surface-diff.mjs`; `surface-scores.json`.
4. Page captures from one list, diffed and scored; load checkpoints.
5. The `check-parity` honesty rule; Programs to **in progress**; PARITY.md's "Components and the process" updated with §6.
6. Message B when the vocabulary lands, with the recipe format and an example.

### Agent B, Programs
- **B1 (no tooling needed). Split the `ProgramsView.swift` monolith** into views named after their catalogue
  entries:
  - `ProgramDaysNavigator`, `ProgramDaysView`, `SessionPlanCard`, `PlanBucketRows`, `PlanDateColumn`,
    `PlanOccurrenceStrip`;
  - `ProgramDayPane`, `ProgramDaySessionRow`, `ProgramDayScheduleActions`, `ProgramDayStatusBulkBar`,
    `ProgramCalendarToolbar`, `ProgramPageTitle`.
  - Each gets a `@web` tag, and its `coveredBy` is replaced by a real `native`. Behaviour doesn't change, and the
    existing captures must still match.
- **B2.** Build the 13 **missing** components:
  - `ProgramOverview`, `ProgramSidebar`, `ProgramStatusBadge`, `BlockHeaderStats`;
  - `FocusGoalsField`, `FocusConflictNotice`;
  - `CompletedSessionCard`/`Header`, `ExecutedPlanSessions`, `OptionalTemplateSelector`, `PlanCopyControls`,
    `PlanGoalHierarchyPanel`.
  - If one doesn't show on phones, mark it `web-only` with a reason.
- **B3 (after Phase 0).** Write state recipes: calendar (selected day, select mode and bulk bar, today, period
  banner, status marks), Days (compare on and off, a day selected, editing a plan, a dirty plan with save and reset,
  copy across), sidebar (Blocks and Goals tabs, deadlines right-aligned), day sheet (each status, schedule and
  move), and every form's validation and conflict ("Taken by …") state. Fixtures: an empty program, a completed
  block, overdue deadlines.
- **B4.** Close gaps until every `programs/*` entry is `matched`/`verified` and every state is covered, in light
  and dark at 390 and 440. Also close the open items in `iphone-parity-native-gaps-2026-12-01.md` §3.

### Agent A, Settings, then New Fractal (after Phase 0)
- **Settings.** Recipes for every section:
  - the section list with its summaries;
  - General: the timezone picker with search; theme System, Light, Dark and Scheduled, with the time fields it
    reveals and the open modal re-theming live; animated icons;
  - Account: the meters, password and email forms with their validation errors, the device list with sign-out
    confirmation, data download, and delete with typed confirmation and the cancel state;
  - Storage: connected, disconnected and error;
  - Getting Started, Sync review and AI Connections.
  - Decide `PrivacySettings` and `ReminderSettings` (both **missing**) from what the web shows at phone width:
    build them or mark them web-only. Close the "Captures in dark and at 440 pt" item.
- **New Fractal** (Selection → `GoalModal` in root-create mode → `GoalFormView`). Recipes:
  - the empty form, typing a name, the level picker, start and due dates with the soft warnings, the SMART
    hints as fields fill, and the required-field errors;
  - submitting: the "Fractal created" toast, landing in Goals, and the selection screen's logo updating;
  - what the web shows first in a new fractal (empty tree, Getting Started) at phone width.
  - Add a journey, `testCreateAFractalFromSelection`, plus the missing `selection` web capture.

### Phase 3, cross-review (both)
- A reviews Programs; B reviews Settings and New Fractal.
- Findings go into the reviewer's notes as failing checkpoints. The owner fixes them.
- After that, a phone build for your dogfood pass.

## Critical files
- Tooling:
  - `client/scripts/surface-recipes.mjs`, `surface-diff.mjs`, `component-diff.mjs` (reuse its perceptual diff),
    `catalog-components.mjs` (reuse its parser), `parity-behind.mjs`, `parity-report.mjs`;
  - `apple/scripts/check-components.mjs`, `check-parity.mjs`, `parity-web.mjs`, `parity-extras.mjs`;
  - `apple/App/UITests/SurfaceRecipeTests.swift`, `ParityCaptureTests.swift`;
  - `tests/fixtures/surface_recipes.json`, `apple/components.catalog.json`, `apple/PARITY.md`.
- Screens:
  - `apple/FractalKit/Sources/FractalUI/Settings/SettingsView.swift`, `Selection/SelectionView.swift`,
    `Goals/GoalFormView.swift`, `Programs/*`;
  - web references: `client/src/components/modals/SettingsModal.jsx`, `components/settings/*`,
    `pages/Selection.jsx`, `components/modals/GoalModal.jsx`, `pages/ProgramCalendarPage.jsx`,
    `components/programs/**`.

## Verification
- Tooling self-test. Deliberately break three things on a branch and confirm each fails CI:
  - hide the "Compare two days" label (paint check);
  - remove a focus hint (state gate and checkpoint);
  - left-align the sidebar deadlines (region parts).
- Per screen:
  - `npm run parity:surfaces` and the page-capture diff, light and dark, 390 and 440: all checkpoints pass and no
    score drops;
  - `check-components` with zero uncovered states in scope; `check-parity`;
  - `swift test`, the journeys (including the new create-fractal one), and the literal, reuse and spec ratchets.
- The cross-review pass is completed and its findings closed.
- A Release build on the phone (asking first), with the real-device checklist, and each dogfood row tagged with
  its catching layer.
- The plan is saved to `planning/iphone-state-parity-2026-12-08.md` once approved.
