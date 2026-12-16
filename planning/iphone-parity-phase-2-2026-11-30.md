# iPhone parity, phase 2: fix the web first, measure honestly, iterate fast, finish every screen natively

## Context

The parity system (catalogue → specs → primitives → diffs → recipes, plan
`planning/iphone-component-parity-system-2026-11-30.md`) is built and producing results.
- **Components:** 65 matched.
- **Overlays:** 33 recipes; 62/66 surfaces match on iPhone 17 Pro and 62/62 on iPhone 12 size.
- **Hand-set iPhone literals:** 1,529 → 1,133.

An audit of the last two passes found four problems that will slow or distort the rest of the work.

1. **The web is the reference, but it is inconsistent.** Every inconsistency gets copied into Swift as a
   one-off.

   | Web debt | Literal | Token or atom |
   |---|---|---|
   | font-size | 1,138 | 242 |
   | padding | 1,041 | 126 |
   | gap | 1,127 | 127 |
   | margin | 475 | 42 |
   | radius | 469 | 261 |
   | buttons (raw `<button>` vs `Button`) | 485 | 173 |
   | inputs (raw `<input>` vs `Input`) | 150 | 9 |

   Also 43 raw `<select>`s, 320 inline `style={{}}` and 206 literal colours. There is no stylelint.
2. **The literal metric is gameable.** About half of the recent drop was literals renamed into
   `private enum Web { static let gridGap: CGFloat = 15 }`.
   - Named constants: 12 → 185.
   - References to the generated specs: 97 → 108.
3. **The catalogue overstates what's missing.** 255 `feature/missing` entries are mostly web sub-files whose
   content already lives inside a larger native view that lacks the `@web` marker. Progress is hard to read.
4. **Iteration is slow.** The cost is not `swift test` (2 s) but the simulator runs:
   - a relaunch per recipe;
   - fixed sleeps (86 in ParityCaptureTests);
   - a separate xcodebuild session per theme;
   - device sizes run one after the other;
   - a build every run.

**Your decisions:**
- iPhone v1 = full web parity, **except admin** (`/:rootId/logs` and `pages/Admin.jsx` stay `web-only`, not
  needed on phone). Landing and demo pages stay web-only as now.
- Native SwiftUI throughout.
- Fixing web inconsistency is a high priority because it raises build quality on both platforms.

## Grade: where things stand, against "full native web parity at high build quality"

| Area | Grade | Why |
|---|---|---|
| Parity system (catalogue, specs, diffs, recipes) | **B+** | Built and working end to end; ratchets in place |
| Web consistency (the reference itself) | **D** | ~15% tokenised spacing and type; atoms bypassed ~3:1; no style lint |
| Honesty of metrics | **C−** | The literal ratchet is bypassed by named constants; the catalogue's "missing" is inflated by unmarked coverage |
| Iteration speed | **D** | Minutes per check; no affected-only runs; fixed sleeps; serial devices and themes |
| Spec coverage beyond primitives | **C** | Overlays compare frames only; inner layout is hand-copied |
| Native coverage | **C** | Primitives done (63/70); 51 overlays and most screens partial |
| CI enforcement | **C** | Tier 0 only; no affected tier, no nightly |
| Real-device validation | **F** | Nothing run on an iPhone 12 or other real device |

**Overall: C.** The machinery is good. The inputs (the web) and the feedback loop (speed, honest metrics)
are now the bottleneck.

## S+ plan: six workstreams

### W1. Fast feedback loop (first: it pays for everything after)

1. **Affected-only runs: `npm run parity:affected`**, a new script `client/scripts/parity-affected.mjs`.
   - Takes `git diff` (or `--since <ref>`) of web and native files.
   - Maps changed files through the catalogue (`web`, `native`, `@web` markers, the import graph from
     `catalog-components.mjs`) to gallery specimens and recipes.
   - Runs only those, on one device and light theme; `--full` adds dark and the 390pt device.
   - Becomes the default check after each batch.
2. **Quick preview mode.** *Changed in implementation:* `surface-peek.sh <id> [theme]` runs one recipe
   through the faster runner, skipping the build when nothing changed. This replaces the per-surface state
   hooks below, which would mean 60–80 bits of test-only code to maintain. The original idea, kept for
   reference: **the app opens a surface itself, with no XCUITest.**
   - Extend the `--gallery` self-capture pattern (`apple/App/Sources/GalleryCapture.swift`) and the
     `FRACTAL_UI_START` route (`RootView.swift:106`).
   - A new `FRACTAL_UI_OPEN=<recipe id>` makes the app present that surface from state, wait until the
     `.paritySurface` frame is stable, and write the PNG and frame JSON to `GALLERY_DIR`.
   - `apple/scripts/surface-peek.sh <id> [theme]`: install, launch with simctl, then diff against the web
     capture.
   - Takes seconds; for the edit-and-look loop. The tap-by-name XCUITest stays as the full check.
3. **Recipe runner speed-ups** (`SurfaceRecipeTests.swift`, `UITestSession.swift`):
   - **One launch per run.** Reset between recipes with a test-only deep link (`fractal-ui://reset?start=…`)
     that dismisses overlays and routes, instead of terminating and relaunching.
   - **Theme switched in the app** through the same hook, so both themes run in one xcodebuild session.
   - **Animations off under `--ui-testing`:** `UIView.setAnimationsEnabled(false)` and a root transaction.
   - **No fixed sleeps.** Wait for an element, or for a frame stable across two polls. Replace the 4 s
     sign-in probe with a launch flag reporting whether a saved session exists.
   - **The same treatment for ParityCaptureTests** (86 sleeps) and the web runner (`waitForTimeout`
     800/600/400 → condition waits).
4. **Parallel runs:**
   - `surface-capture.sh --shards N` clones the simulator (`xcrun simctl clone`).
   - It runs `test-without-building` on each shard with a split `RECIPES_ONLY` and per-shard results files,
     then merges them.
   - The two device sizes run at the same time.
5. **Build skipping.**
   - Hash the app and UI-test sources plus `client/dist`; skip `build-for-testing` when unchanged.
   - Add `COMPILER_INDEX_STORE_ENABLE=NO`.
6. **Documented cadence** (handoff and PARITY.md process):

   | When | What | Time |
   |---|---|---|
   | Every edit | tier 0 + `swift test` | ~5 s |
   | Visual loop | `surface-peek` | seconds |
   | After each batch | `parity:affected` | under a minute |
   | Before a commit | `parity:affected --full` | a few minutes |
   | Nightly | full run | — |

**Target:** the full overlay run at least 4× faster than today's ~6 min per device. Measure before and after
and record both.

### W2. Fix the web where it is inconsistent (high priority)

The aim is one way to do each thing on the web, so the iPhone copies a system rather than one-offs.
Visual change on the web is allowed but must be deliberate: each batch is checked with the visual sweep and
its diffs approved.

1. **Measure and ratchet.** A new `client/scripts/check-web-styles.mjs`, modelled on
   `check-native-literals.mjs`.
   - Per file, it counts:
     - literal font-size, padding, margin, gap and radius values;
     - literal colours;
     - inline `style={{}}`;
     - raw `<button>`, `<input>` and `<select>`.
   - Budgets in `client/web-style-budget.json`; they only fall.
   - Runs in tier 0 and the frontend CI lint job.
   - Plus **stylelint** (`stylelint-declaration-strict-value` for colour, font-size and radius) as a
     warning-level guide in editors.
2. **Snap to the scale.** A codemod, `client/scripts/snap-to-tokens.mjs`:
   - It rewrites literals that sit within 1px of a token (`--space-*`, `--font-size-*`, `--radius-*`) to
     the token.
   - It lists the rest as genuine one-offs, for a decision: add a token, pick the nearest one, or keep it
     with a `/* one-off: reason */` comment that the ratchet allows.
   - It runs per directory in batches, each verified by the visual sweep.
3. **Consolidate onto the atoms.**
   - Order: by catalogue used-by count and by which iPhone screens use them.
   - Raw buttons → `Button`/`IconButton`/`CloseButton`; inputs → `Input`/`TextArea`; selects → `Select`.
   - Text styles → `Typography`; inline styles → CSS modules.
   - Where a raw element exists because the atom lacks a variant, **add the variant to the atom** (and its
     gallery specimen). Don't keep the one-off.
4. **Web debt from the catalogue.** Entries with `webDebt` (inconsistent specs across instances that should
   match) become the W2 work list. Closing them regenerates `component_specs.json`, and the iPhone
   follows through the shared components.
5. **Sequence with the native work.** Before a screen's native completion (W4), its web code is cleaned in
   the same pass. That way the native work copies the cleaned version.

### W3. Honest metrics and specs for whole surfaces

1. **Close the renaming loophole.**
   - `check-native-literals.mjs` also counts `static let …: CGFloat = <number>` and `Color(hex:)` constants
     outside `Primitives/`, `Gallery/` and generated files.
   - A named constant is allowed without counting only when it carries `// web: <css file>:<selector>`, and
     `check-native-literals` verifies that file exists.
   - Re-baseline the budget once, recording the true starting number.
2. **Specs per surface, generated from the web as rendered.**
   - The web recipe runner (`surface-recipes.mjs`) already opens every overlay. It also records computed
     styles (fonts, padding, gaps, radii, colours as token names) for the elements marked
     `data-parity-part="<name>"` inside each surface.
   - Output: `tests/fixtures/surface_specs.json`, then codegen (in `generate-component-specs.mjs`) to
     `FractalDesign/SurfaceSpecs.swift`, e.g. `SurfaceSpec.ProgramOptions.rowGap`.
   - These replace the hand-written `enum Web` blocks. A web change to a surface's CSS changes the
     generated values, and `parity:behind` lists it.
3. **Screen checks by structure as well as frame.** Screens and overlays are compared by element tree:
   - which marked parts exist, in what order, with what accessible labels;
   - their geometry within 2pt.

   Pixel diffs stay for shared components. This makes screen failures specific ("missing part: footer.delete")
   rather than a score.
4. **Make the catalogue reflect reality.**
   - Add `coveredBy` on catalogue entries: a web sub-file implemented inside a larger native view, with an
     `@web` marker naming each sub-file it covers.
   - A one-off pass marks the existing coverage.
   - The report then shows true matched / partial / missing per screen.

### W4. Finish every screen natively (v1 = full web parity, admin excluded)

Admin screens and their components stay `web-only` with reason "admin: not needed on phone". The W3.4 pass
confirms every admin-only component is marked so, and W2's web cleanup of admin files is lower priority
(after the phone screens).

Work screen by screen. Each screen's definition of done:
- its web code is cleaned (W2);
- every component and overlay on it is `matched` or `coveredBy`;
- each overlay has a recipe passing at both sizes and themes;
- it's built from shared components and specs with no uncited literals;
- its journey passes;
- it's checked on your iPhone 12 (W5).

**Order** (most used and most shared components first, so later screens get cheaper):
1. Session Detail, with its side pane (95 literals), activity menus, tag editor, goal link picker, time
   adjuster and circuit editor
2. Goals and Goal Detail: the views (67) and all their sub-views (Add Child, Move, Convert, Delete,
   Complete, Review)
3. Sessions and Create Session (52), including the plan chooser and the `ActivityPickerModal` recipes
   still open
4. Programs: the day editor, period form, program goals and move day
5. Notes, and the FilterPane (62)
6. Analytics (63)
7. Activities and Templates
8. Settings, Selection and sign-in
9. Composites still missing (NoteCard, ChartLegendPanel, CalendarHeatmap, PrescriptionEditor, …) as each
   screen needs them

**Overlay recipes cover every overlay in the catalogue** (58 today: 51 missing and 7 partial), so the 60–80
target is set by the catalogue, not chosen.

### W5. Check on a real iPhone

- **A repeatable install:** document a run script for a dev build on your iPhone 12 against a local or staging
  server, or TestFlight if signing is set up.
- **`apple/dogfood.md`:**
  - a short log of issues found in real use (screen, what happened, severity);
  - each one becomes a recipe, journey or backlog entry so it can't come back;
  - reviewed at the start of each pass.
- **Real-device-only checks:**
  - safe areas on a notched 390pt screen;
  - keyboard avoidance;
  - performance (scroll and first load);
  - sync over a real network.

### W6. CI and governance

1. **Tier 1 job** (macOS, path-filtered): runs `parity:affected` on PRs that touch catalogued web or native
   files; fails on a ratchet drop.
2. **Tier 2 nightly:**
   - full gallery, recipes and screens, both themes, both sizes, sharded;
   - publishes the report as a CI artifact;
   - opens an issue on a regression.
3. **Step G** (enhancements switch), after W4 reaches Programs, so it lands on a mostly matched base.
4. **Agent briefs.** Handoffs set an outcome ("Session Detail done to the definition above") with the metrics
   as guardrails, not targets. Each pass reports the real count of shared-component and spec uses alongside
   the literal count.

## Order of work

| Step | What | Done when |
|---|---|---|
| 1 | W3.1 honest literal count + re-baseline; fix the stale handoff lines | Budget reflects named constants; handoff accurate |
| 2 | W1.1–1.3 affected runs, quick preview, runner speed-ups | Before/after timings recorded; full run ≥4× faster |
| 3 | W2.1 web style ratchet + stylelint, in tier 0 and CI | Budgets written; CI fails on a rise |
| 4 | W3.4 `coveredBy` pass | Report shows true per-screen coverage |
| 5 | W3.2–3.3 surface specs + structure checks | Codegen in use for one surface end to end |
| 6 | W2.2–2.5 + W4, a screen at a time (Session Detail first) | Each screen meets its definition of done; web budgets falling |
| 7 | W1.4–1.5 sharding and build skipping; W6.1 tier 1 | Parallel runs; PR job live |
| 8 | W5 install and dogfood log, running from step 6 onward | Issues found on device get a test |
| 9 | W6.2 nightly, W6.3 step G | Nightly green; enhancements behind the switch |

## Critical files

- **New:**
  - scripts: `client/scripts/parity-affected.mjs`, `client/scripts/check-web-styles.mjs`,
    `client/scripts/snap-to-tokens.mjs`, `apple/scripts/surface-peek.sh`
  - data: `client/web-style-budget.json`, `tests/fixtures/surface_specs.json`,
    `FractalDesign/SurfaceSpecs.swift` (generated), `apple/dogfood.md`
  - CI: the stylelint config; `.github/workflows/` tier 1 and nightly jobs
- **Changed:**
  - checks: `apple/scripts/check-native-literals.mjs` (named constants, citations),
    `client/scripts/catalog-components.mjs` and `apple/scripts/check-components.mjs` (`coveredBy`)
  - web runner: `client/scripts/surface-recipes.mjs` (part styles, condition waits)
  - native capture: `apple/scripts/generate-component-specs.mjs` (surface codegen),
    `apple/scripts/surface-capture.sh` (shards, build skip),
    `apple/App/UITests/SurfaceRecipeTests.swift`, `UITestSession.swift`, `ParityCaptureTests.swift`
  - app hooks: `apple/App/Sources/GalleryCapture.swift` (`FRACTAL_UI_OPEN`),
    `FractalUI/Root/RootView.swift` (reset and theme hook, animations off)
  - CI and docs: `.github/workflows/frontend-ci.yml` and `apple-ci.yml`, `apple/PARITY.md` (cadence and
    definition of done), the handoff doc
  - screens and atoms: web screens and atoms under `client/src/components/**` and `client/src/pages/**` as
    W2 proceeds; native screens under `FractalUI/**` as W4 proceeds
- **Reused:**
  - `check-native-literals.mjs` (ratchet pattern), `showcaseSession.mjs` and `FileCredentialStore`
    (saved sessions)
  - `parityDevices.mjs` (device sizes), `parity-behind.mjs`, `parity-report.mjs`
  - the visual sweep (`run-sweep.mjs`, `visual-sweep.yml`) to approve web visual changes
  - `maintainability-audit.mjs`
  - `design-tokens.css` → `export-design-tokens.mjs`

## Verification

- **Speed:** time the full overlay run and one affected run before and after W1; record them in the plan.
  `surface-peek` returns a capture in under 20 s on a warm build.
- **Ratchets:**
  - adding a literal, uncited named constant, raw `<button>` or literal CSS value to a touched file fails
    tier 0;
  - `--update` only lowers budgets.
- **Surface specs:** changing one CSS value in a recipe's module changes `surface_specs.json` and
  `SurfaceSpecs.swift`, and the native diff flags the surface until rebuilt.
- **Web cleanup:** after each batch, `./run-tests.sh frontend`, lint and the visual sweep pass. Any visual diff
  is intended and listed in the batch notes.
- **Per screen:** the definition of done in W4, checked by `parity:affected --full`, the journeys,
  `swift test` and a check on the iPhone 12.
- **Overall:** the parity report (republished each pass) shows true per-screen coverage rising and no score
  dropping. The behind-list is empty for finished screens.

## Progress

- **2026-11-30, step 1 done.**
  - `check-native-literals.mjs` now counts named numeric constants (`static let x: CGFloat = 15`) unless
    their line cites the web rule (`// web: <path> .selector`); a citation to a missing file fails.
  - Re-baselined once: **1,327** literals (the 1,133 reported earlier hid 194 named constants).
  - Handoff stale lines fixed; PARITY.md updated.
  - Next: step 2 (W1.1–1.3, the fast loop).
- **2026-12-01, steps 3 & 4 done (W2.1, W2.2 dry run, W3.4).**
  - Added `client/scripts/check-web-styles.mjs` + baseline `client/web-style-budget.json` (**5,096** items
    across 470 files: `fontSize 1,040`, `padding 1,080`, `margin 501`, `gap 1,009`, `radius 460`,
    `color 110`, `inlineStyle 314`, `rawButton 400`, `rawInput 140`, `rawSelect 42`), wired into
    `npm run check:web-styles`, `frontend-ci.yml` Lint, and `apple-ci.yml` tier 0.
  - Added `stylelint` + `stylelint-declaration-strict-value` (`client/.stylelintrc.json`, `npm run lint:css`)
    at warning severity (`0 errors, 1,718 warnings`).
  - Added `client/scripts/snap-to-tokens.mjs` (dry-run report in `planning/web-style-snap-report-2026-12-01.md`;
    `--write` implemented, not yet run): **3,302 / 4,654 (70.9%)** CSS length literals snap within 1px
    (2,906 exact, 396 ±1px); 1,352 true one-offs across 52 values.
  - Added `coveredBy` support to `catalog-components.mjs` and `check-components.mjs`, and audited the 255
    `feature/missing` entries against native SwiftUI views: **191** marked `coveredBy` (`feature/missing`
    255 → 64; parity backlog 168 → 103 known gaps; admin stays `web-only`).

- **2026-12-01, step 2 (W1.1–1.3) done.** Timings, full overlay set (33 recipes × 2 themes):

  | Runner | Before | After |
  |---|---|---|
  | Web (`surface-recipes.mjs`) | 273 s | ~35 s (4 pages per theme, both themes at once, waits on animations) |
  | iPhone, XCUITest | ~1,324 s | ~660 s (one launch, open link, no sleeps); kept as the nightly check |
  | iPhone, in-app driver (new default) | — | **~57 s** (~90 s with build check and install) |

  - `npm run parity:affected` maps changed files to recipes and specimens; `surface-peek.sh` runs one.
  - The in-app driver (`apple/App/Sources/RecipeDriver.swift`) reads the app's own accessibility tree.
    That needed `.onActivate` / name-level accessibility actions where rows used `onTapGesture`: a VoiceOver
    fix too. Five rows with controls inside are still `onTapGesture` (Analytics pane, Goal Activities row,
    Session Plan item, Session Activity Card ×2, Session Side Pane goal): follow-up.
  - Tried and dropped: Xcode parallel testing across simulator clones (slower: fresh clones each run, CPU
    contention). Persistent clones aren't needed now that the driver is fast.
  - Found: the test server's seed dates program days from the day it runs; restart it daily.
- **2026-12-01, phase 3 (W3.2/W3.3) in progress.**
  - **Second test server.** `BROWSER_SERVER_PORT` on `scripts/browser_test_server.py`; `PARITY_BASE_URL`
    reaches the web runner, the in-app driver and the UI tests (`TEST_RUNNER_PARITY_BASE_URL`); browser
    sessions are saved per port. `surface-capture.sh` clears the app's data when a simulator switches servers
    (every seed's showcase account has the same id). Parity captures run on 8013 while sweeps use 8012.
  - **VoiceOver gaps closed:** rows whose only tap was `onTapGesture` now act from their name (Goal
    Activities group, Session Plan item, Session Activity Card name and set number, Session Side Pane goal);
    `FGTextField` names its field by its label. The Analytics pane needs nothing (its controls focus it).
  - **What an overlay holds (W3.3).** Both runners list each surface's headings, buttons, fields, pickers and
    toggles by accessible name and box; `surface-diff.mjs` matches them and reports missing, extra and moved
    (>4pt). The app side scopes to the panel through a test-only group (`parity.panel.<kind>`). First result:
    6 of 33 surfaces hold the same parts; the rest are a worklist (unnamed fields, Settings modal contents,
    Programs sidebar blocks, goal-filter toggles, heatmap cells, Goal Detail's footer outside its panel).
  - **Sizes from the web's CSS (W3.2).** `apple/scripts/generate-web-css.mjs` resolves the rules Swift
    references (`WebCSS.<Module>.<rule>.<property>`, modules in `apple/web-css.json`) at phone width into
    `FractalDesign/WebCSS.swift`; `--check` runs in the frontend CI job. First use: ActivitySheets' six
    CSS-backed constants (literals 1,327 → 1,321). Changed from the plan's runtime extraction: reading the CSS
    module directly needs no browser or per-element markers, and is exactly what the hand copies came from.
- **2026-12-01, step 6 (W4, Session Detail) under way.**
  - Overlay contents named as on the web (`233dbb54`, `ec3f25c1`): labelled fields, filter toggles, Settings
    opening on its list, Programs sidebar block headings, the active block expanded; declared deviations in
    `apple/parity-deviations.json` for controls that are system pickers by design.
  - The web's new atom variants built natively (`879105f6`): Button chip/dangerOutline/link and xs, Input
    sm/bare, Select sm; 7 of 8 new specimens match (select.sm 0.90, the existing text-placement near miss).
  - **Session Options is the web's modal** (was a system action sheet): option cards, the inline Save as
    Template form, Duplicate only when the session is completed and no other session is running. First full
    surface sized from `WebCSS` (`SessionOptionsModal.module.css`); the generator now reads border widths.
  - Headings compare by position and height, not width (the web's heading box spans its block; the app's
    hugs its text).
  - Open (from `iphone-parity-native-gaps-2026-12-01.md`): the activity "···" menu and time adjust are
    dropdowns on the web; add-chart is a dropdown and Program Goals a sheet; Program Days lacks "New program
    day"; add-child and period-create size differently.
- **2026-12-01, Session Detail: menus and side pane.**
  - The activity "···" menu and time adjust are the web's dropdowns (were a system Menu and an inline
    editor); "Copy values from previous instance" added (GET …/activities/{id}/history?limit=1).
  - The side pane's SessionInfoPanel rebuilt as the web's (heading, Started/Ended rows with ± and edit,
    Created, Planned), sized from `WebCSS`; pane header and Completed button named as the web names them.
  - Literals 1,321 → 1,299 (all removed values; the checker no longer counts `spacing: .zero`).
  - Web bug handed over: the session time panel overflows the sheet's left edge on phones.
  - Next: goal scoping (the side pane's "Scope activities to …" buttons, the scoped picker, the card's goal
    link control), which retires the "Link to goals…" deviation.
