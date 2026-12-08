# Parity burn-down for Agent B, with Agent A as auditor (2026-12-08)

## Context

The per-screen assessment (2026-12-08, `d9f6e390` + `e788f23e`) puts the iPhone app at about **68% parity**
with mobile web. Features are near-complete everywhere. What's left is content placement and paint (most failures are
parts a few points off, usually one spacing cause repeated down a list), states that recipes show but don't
declare, and two screens with no recipes at all.

Seven items, ordered by parity gained per hour, go to **Agent B** to implement. **Agent A (me)** stops building
and audits: I verify each gate against the numbers, not the descriptions, and either sign it off or send back
findings as failing checkpoints.

Score by screen (features 30%, frames 15%, contents 25%, pixels 10%, states 20%; method in the assessment):

| Screen | Now | Target after this plan |
|---|---|---|
| Sessions | 64% | 85% |
| Notes | 69% | 85% |
| Activities | 64% | 80% |
| Templates | 63% | 80% |
| Analytics | 57% | 80% |
| Goals + Goal Detail | 66% | 80% |
| Fractal list | 74% | 90% |
| Programs | 66% | 80% |
| Session Detail | 76% | 85% (states only) |
| Sign in / Create Session | ~60% / ~51% (unmeasured) | measured, then ≥ 75% |
| **Overall** | **68%** | **≥ 82%** |

## Grade: the parity work today

| Area | Grade | Why |
|---|---|---|
| Tooling (recipes, paint, states, ratchets) | **A−** | All in place; the scores per device, the backlog and the deviations are sound |
| Shared components (goal picker, date field) | **C** | One goal-picker frame cause costs ~180 parts across 3 screens; the date placeholder colour is wrong everywhere |
| State coverage | **D** | 3 screens declare their states; Session Detail declares 18% of 1,205, Goals 0 of 35, Analytics 0 of 19 |
| Measurement coverage | **C** | Sign in and Create Session have no recipes; the test fractal's id isn't a UUID, so the web runs on default levels |
| Programs (B's B1–B4) | **C+** | The code moved forward; 0 states declared, 13 recipes unscored, 3 of 31 captures fully matching |
| Process discipline | **B−** | Commits lacked before/after numbers; one regression reached a commit |

**Overall: C+.** The tooling is strong, but the measured parity lags it.

## Rules for Agent B (apply to every item)

1. **Measure first, fix second.** Before an item, run its recipes on both platforms and save the checklist
   (`node client/scripts/surface-diff.mjs --only <ids> --checklist /tmp/<item>-before.md`). After it, the same into
   `-after.md`. Every commit message carries the before → after counts: frames, contents, pixels and states.
2. **Shared components first.** A fix in a shared component (`FractalUI/Components`, `Primitives`) beats
   per-screen patches. Never add hand-set sizes where a spec, a `WebCSS` value or a cited constant fits. The
   literal and reuse budgets only fall; raising one needs a line in the commit saying why.
3. **No green by declaration.** A deviation or `stateDecisions` entry needs a reason, and for a deviation, my
   sign-off. Don't record a lower score (`--update`) to make the ratchet pass unless the change is intended, and
   say so in the commit.
4. **Build in your own worktree** (`git worktree add`), not the shared checkout. Use your own test server port
   (8017, or 8016 if mine is down). `apple/.build` is shared, so give captures their own output directory.
5. **Stop at each audit gate** (below). Post the gate report, then wait for my sign-off before starting the
   next item that depends on it. Independent items can go ahead.
6. **Commit per item, uncommitted until verified,** with `swift test`, the iOS build, `check-components`,
   `check-parity`, `check-native-literals`, `check-native-reuse` and `generate-web-css --check` all green.

## The work

### Item 1: the goal picker's rows (Sessions, Notes, Activities). Gate G1.
- **Cause, measured:** in `sessions.filter-goal`, `notes.filter-goal` and `activities.associate-goals`, each
  goal-name button is offset by depth (x −34, −58, −82: 24pt per level) and is 16.5pt taller. The iPhone's
  element is the indented row (icon and name); the web's button is the name alone, at the row's own height.
- **Fix:** `apple/FractalKit/Sources/FractalUI/Components/GoalPicker.swift` (with `GoalHierarchy.swift`'s
  picker variant). Give the name its own accessibility element at the web's box: reference
  `client/src/components/goals/GoalPicker.module.css` and `GoalHierarchyList.module.css`.
- **Also in `activities.associate-goals`:**
  - The surface includes the builder sheet behind it (extra `heading:edit activity scale practice`,
    `field:activity name`): the picker's `.paritySurface` panel scope is wrong.
  - Some rows' "Select …" toggles are missing.
- **Accept:** in all three recipes, moved parts fall by at least 90%, there are no missing or extra parts, and
  no score drops.

### Item 2: declare the states every recipe shows (all screens). Gate G2.
- For every recipe and checkpoint outside Settings and New Fractal, add `"states"` naming the states it shows.
  Use ids from `node client/scripts/parity-states.mjs --screen <page>`, with `*` globs. Programs first (its 24
  recipes), then Session Detail, Sessions, Notes, Goals, Activities, Templates, Analytics.
- Where a state can't happen on a phone, record `stateDecisions` with decision and reason: `n/a-phone` (desktop
  tabs, for example) or `n/a-touch`.
- Where a state needs a recipe that doesn't exist yet, write the recipe: hold/fail for loading and error, data
  variants via `apple/scripts/parity-extras.mjs`.
- Then `node client/scripts/catalog-components.mjs` and `node apple/scripts/check-components.mjs --update-backlog`.
- **Accept:** state coverage of at least 60% on every screen. Programs gaps fall from 350 to at most 150. Every
  decision has a reason. Spot checks: I'll pick 10 claimed states and look at the capture for each.

### Item 3: the Sessions filter sheet. Gate G3.
- `sessions.filters` has:
  - 10 heatmap days missing (late November and December, `button:2026 11 29 1 session` …);
  - the rest offset +84pt in x: the iPhone's heatmap shows a different window of days, or starts at a different
    column;
  - `toggle:heat by session duration` 6.5pt narrower.
- **Fix:** `FractalUI/Sessions/SessionsFilterPane.swift` and the heatmap component, against
  `client/src/components/sessions/` and the shared heatmap's CSS. The same window and columns as the web, with
  each day named as the web names it ("2026-11-29: 1 session").
- **Accept:** no missing days, moved under 5, no score drop. `notes.filters` uses the same heatmap, so it must not
  get worse.

### Item 4: focused fixes on four screens. Gate G4.
- **Fractal list (`page.selection`):**
  - each card's title is a heading on the web (`heading:play jazz guitar…`), so the iPhone's card title needs the
    heading trait;
  - card buttons are 107pt wide / 132pt tall off: the web's card button is the title row only (check
    `Selection.jsx`);
  - `button:admin` and `heading:fractal goals` are offset.
- **Templates (`templates.edit`):**
  - the section reorder buttons are missing ("Move section Warm up up/down", "Move Scale Practice up/down" in
    `TemplateBuilderModal.jsx`);
  - the colour swatches are buttons named by hex on the iPhone (`button:#4a90e2`): match the web's control and
    name;
  - fields and "+ Add section" are offset.
- **Analytics (`page.analytics`):**
  - "Empty analytics view" heading, "Split panel", "Minimize analytics panel header" and "Close analytics window"
    are missing;
  - "+ Split" and "Query console" are extra: names and structure differ from `client/src/pages/Analytics.jsx`
    and `components/analytics/`;
  - the category buttons are offset;
  - `analytics.saved` is 7.1pt short.
- **Goals (`page.goals`):** the iPhone exposes each tree node as a button with its whole meta text ("Play jazz
  guitar… Age 4.0m"). Match how the web's flow tree exposes nodes (`components/flowTree/FlowTreeNode.jsx`).
  Don't change what VoiceOver can do; change what it reads.
- **The shared date field** (`FractalUI/Primitives/FGControls.swift` `FGDateField`): an empty field's placeholder
  in the field's text colour, as Chrome draws an empty date input. That closes the paint differences in
  `selection.new-fractal` and `programs.period-create`.
- **Accept:** each recipe named here has no missing or extra parts, moved under 5, no score drop. The
  date-field change re-runs every recipe with a date field.

### Item 5: recipes for Sign in and Create Session. Gate G5.
- **Runners:** a recipe field `"session": "signed-out"`. The web runner uses a fresh context without the saved
  session. The app's driver signs out first (keep the saved session to restore after) and signs in again after
  the recipe.
- **Recipes:**
  - `auth.login` (empty, then a failed sign-in with its error message, then "Forgot password?");
  - `auth.signup` (the form, its 16+ and Terms consent, a field error);
  - `create-session` (the start page, a template chosen);
  - `create-session.quick` (adding an activity);
  - Create Session's program-day source and its empty state.
  - Each with checkpoints and `states`.
- Then fix what they find, to the same acceptance as item 4.
- **Accept:** both screens measured, at least 75% on the assessment's formula.

### Item 6: a UUID for the test fractal. Gate G6.
- The web's `GoalLevelsContext` reads the fractal from the path only when it's a UUID; the test fractal is
  `sweep-showcase-root`. So in every recipe the web shows the system's default levels, which skews goal colours,
  icons and Goal Characteristics.
- Give it a fixed UUID as one constant per language, read everywhere else:
  - the seeds (`scripts/browser_showcase_seed.py` `SHOWCASE_ROOT_ID`, `scripts/browser_large_seed.py`);
  - the web runners (`client/scripts/surface-recipes.mjs`, `apple/scripts/parity-web.mjs`,
    `apple/scripts/parity-extras.mjs`);
  - the e2e specs (`client/e2e/demo.spec.js`, `demoIds.js`, `sweep/manifest.js`);
  - the app's test code (`apple/App/Sources/RecipeDriver.swift`, `apple/App/UITests/*.swift`).
- Reseed. Keep the web's UUID rule; it's right for real data.
- **Accept:** the web's Goal Characteristics recipe shows the fractal's five levels; the full suite runs on both
  platforms; the e2e sweep passes. Re-record scores only where the levels' colours legitimately changed, each
  listed in the commit.

### Item 7: Programs, from the audit. Gate G7.
- Finish the audit list:
  - the Days view region (the iPhone's `.parityRegion("programs-days-main")` should wrap only the main section,
    as `ProgramDaysView.jsx:108` does) and its missing empty-day message;
  - `programs.calendar-select` failing on the web;
  - the block subtitle ("Week 3 of 4", not "4 weeks", with the current week worked out as the web's block header
    does);
  - scores recorded for all 24 Programs recipes;
  - then the checklist: 84 missing/extra, 16 of 64 frames off.
- Mark a component `matched` only when its recipes pass.
- **Accept:** frames at least 60 of 64, contents at least 80% on the formula, 0 unscored recipes, Programs ≥ 80%.

## Order and parallelism

1. Item 6 first: it changes what the web measures for Goals, Settings and Programs, so earlier numbers would
   move under the other items.
2. Then 1 (one shared component, three screens) and 2 (no app change) side by side.
3. Then 3, 4 and 7 in any order.
4. Item 5 last: it needs runner changes.

## Audit gates (Agent A)

For each gate, Agent B posts:
- the before and after checklists;
- the assessment table's row for each screen touched (re-run the assessment script; I'll put it in
  `client/scripts/parity-assess.mjs` before G1 so we both use the same numbers);
- the commit hash;
- the checks' output.

I then:
1. re-run the gate's recipes on both platforms in my own worktree, from the commit;
2. compare the numbers with B's report; a difference beyond run-to-run noise (pixels ±0.01) fails the gate;
3. look at the captures side by side for 3 to 5 surfaces, including ones B didn't mention;
4. check the rules: budgets, citations, deviations, states claimed versus captured;
5. sign off, or reply with numbered findings, each a recipe checkpoint that fails until fixed.

I also run the full suite once at the end and report the final per-screen table.

## My preparation (before G1)
- `client/scripts/parity-assess.mjs`: the assessment as a script (per-screen features, frames, contents,
  pixels, states, and the weighted %), so B and I compute the same thing.
- The hand-off brief for Agent B (below), saved alongside this plan.

## Critical files
- **Goal picker:** `apple/FractalKit/Sources/FractalUI/Components/GoalPicker.swift`, `GoalHierarchy.swift`.
- **Heatmap and Sessions filters:** `FractalUI/Sessions/SessionsFilterPane.swift` and the heatmap component;
  the web's `client/src/components/sessions/`.
- **Item 4 screens:** `FractalUI/Selection/SelectionView.swift`, `FractalUI/Activities/TemplatesView.swift`,
  `FractalUI/Analytics/AnalyticsView.swift`, `FractalUI/Goals/GoalsTreeView.swift`, and `FGDateField` in
  `Primitives/FGControls.swift`.
- **Runners:** `client/scripts/surface-recipes.mjs`, `apple/App/Sources/RecipeDriver.swift`,
  `apple/App/UITests/SurfaceRecipeTests.swift`.
- **Data:** `tests/fixtures/surface_recipes.json`, `apple/components.catalog.json`, `apple/parity-backlog.json`,
  `apple/surface-scores.json`, `scripts/browser_showcase_seed.py`.

## Verification
- **Per gate:** B's report, then my independent re-run from the commit, a side-by-side look, and the rule
  checks.
- **At the end:**
  - the full recipe suite on both platforms (iPhone 17 Pro);
  - the assessment table, overall ≥ 82% and no screen below 75%;
  - `swift test`, the iOS build, and all parity checks green;
  - a Release build on your phone for your dogfood pass.
- The plan is saved to `planning/parity-burndown-agent-b-2026-12-08.md` once approved, and the brief goes to
  Agent B.
