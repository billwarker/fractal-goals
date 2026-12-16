# iPhone ↔ mobile-web component parity: a catalogue, contracts and checks, then iPhone enhancements

## Context

The iPhone app has been rebuilt screen by screen (by me and by another agent), checked by eye against
side-by-side captures. The result works, but the look drifts between screens because there is no shared,
enforced definition of what a "card", "button" or "sheet" is on iPhone. The numbers bear this out:

- **Native literals instead of tokens:**
  - font sizes 684 literal vs 116 token
  - padding 570 vs 86
  - corner radii 405 vs 40
- **Duplicate primitives:** five separate native button styles (AppButton, Small, Ghost, Group, Chip). The
  web has one `Button` atom with variants and sizes.
- **What is tracked:** parity only per screen and route (`apple/PARITY.md`, checked by
  `apple/scripts/check-parity.mjs`). None of the web's ~465 components is mapped to a native equivalent;
  only 78 doc comments name one.
- **The web is only partly tokenised itself:**
  - font sizes 1,053 px vs 242 token
  - 458 raw `<button>`s beside 102 `Button` atom uses

  So matching tokens is not enough; the web **as rendered** is the reference (your choice).

**Hidden surfaces:** much of the app only appears on interaction: modals, sheets, menus, option and
settings panels, pickers, confirms, tooltips, toasts and inline editors. 49 web files render a `Modal`, but
the visual sweep opens just 4 overlays, so most of these have never been captured on either platform.

**The Mac app is the web build in a Tauri window.** As new work lands web or Mac first, the iPhone is the
only client that can fall behind.

The outcome you asked for:

1. Every frontend component **and every interaction-revealed surface** catalogued and tagged with its
   iPhone equivalent.
2. A measured base level of parity for each, enforced in CI as a ratchet, at a CI cost kept small.
3. A running **"iPhone is behind"** ledger: what changed on web since the iPhone last matched, and what is
   new.
4. Only then, iPhone-specific enhancements: declared, reviewed, and switchable off so the baseline stays
   measurable.

## Grade: the codebase today, against this goal

| Area | Grade | Why |
|---|---|---|
| Inventory and mapping | **D** | Screen and route table only. No component-level catalogue; mapping lives in scattered doc comments |
| Shared design tokens | **B** | Colours (both themes), spacing, radius and type scale are exported from `design-tokens.css` to `FractalDesign/Tokens.json` |
| Token adoption | **D** | Web ~20% tokenised; native ~15% |
| Native primitive layer | **D** | No 1:1 primitives for the web atoms. Several duplicate styles; each screen re-derives sizes |
| Verification | **C** | Screen captures are taken side by side but judged by eye. `check-parity` checks table completeness, not looks. Behaviour journeys and shared fixtures are good (B+) |
| Hidden surfaces | **F** | Only 4 of the 49+ modal and overlay surfaces are in the sweep; none have a native capture recipe |
| Knowing when iPhone falls behind | **F** | Nothing records which web version the iPhone last matched. A web change silently leaves the iPhone stale |
| Enhancement governance | **F** | No notion of "baseline vs iPhone improvement"; changes simply diverge |

**Overall: D+.** Behaviour parity is strong (shared fixtures, journeys), but visual and component parity has
no system: no catalogue, no contract, no measurement.

## S+ plan

A four-layer system: **Catalogue → Contract → Primitives → Measurement**, plus an **Enhancement** layer on
top that is off during measurement.

### 1. The component catalogue (the single map)

- **`apple/components.catalog.json`, one entry per web component file**, generated and kept honest by a
  script:

  ```json
  { "id": "atoms/Button", "web": "client/src/components/atoms/Button.jsx",
    "layer": "primitive", "native": "FractalUI/Primitives/FGButton.swift#FGButton",
    "status": "matched", "variants": ["primary","secondary","success","danger","ghost"],
    "sizes": ["sm","md","lg"], "gallery": ["button.primary.md", "..."],
    "score": { "light": 0.991, "dark": 0.988 }, "webDebt": [], "enhancements": [], "deviations": [] }
  ```

- **Layers:**
  - `primitive`: atoms, plus common building blocks such as ViewToggleTabs, SidePaneHeader,
    SelectableCard, EmptyState, StepContainer, SectionHeader, HeaderButton, MobilePageFooter, Modal and
    BottomSheet.
  - `composite`: shared feature pieces (cards, rows, pickers).
  - `feature`: screen-specific pieces.
  - `overlay`: anything shown on interaction (modal, sheet, menu, popover, tooltip, toast, confirm, picker,
    side pane, inline editor). The generator marks a component `overlay` automatically when it renders
    `Modal`, `DropdownMenu`, `Tooltip`, `ResponsiveSidePane`, `OptionSelectionModal`, `DeleteConfirmModal`,
    `ConfirmationModal` or `notify.*`. Each one must name a **surface recipe** (section 4b).
  - `screen`: pages; these link to the PARITY.md screen sections.
- **Statuses:**
  - `matched`, `partial`, `missing`
  - `web-only` (admin, landing, demo): explicit, with a reason
  - `native-only`: an iPhone affordance with no web counterpart, e.g. the system sign-in sheet
- **Generator, `client/scripts/catalog-components.mjs`:**
  - Walks `client/src/components` and `pages`, and reads each file's default export and imports.
  - Records **used-by counts**, so primitives used everywhere rank first.
  - Merges into the catalogue without overwriting hand-set fields.
- **Tag at both ends, machine-readable:**
  - Web: a JSDoc `@native FGButton` (optional; the catalogue holds the truth).
  - Native: each primitive and feature view carries a `// @web atoms/Button` marker. This formalises today's
    doc comments.
- **Check, `apple/scripts/check-components.mjs`** (wired into CI next to `check-parity.mjs`). It fails when:
  - a web component has no catalogue entry, or an entry points at a deleted file;
  - a `native` reference doesn't exist, or lacks the matching `@web` marker;
  - a screen marked `native` in PARITY.md uses a component whose entry is `missing`.
- **Report, `apple/scripts/parity-report.mjs`:** a generated HTML page that lists every component with its
  web and native gallery images, diff, score, status, web debt and enhancements. Published as a private
  Artifact after each run, so you can review drift visually.

### 2. The contract: measured from the web as rendered

- **Web component gallery:**
  - Route `/__gallery`, only in builds made with `VITE_COMPONENT_GALLERY=1`; the test server's build has it,
    production does not.
  - Renders every catalogued primitive and composite, in each variant, size and state (default, disabled,
    selected, error, loading), with fixed sample data.
  - Each specimen has `data-gallery-id`.
- **Spec extraction, `client/scripts/extract-component-specs.mjs`** (Playwright):
  - Runs at 390 pt in light and dark.
  - Reads each specimen's **computed styles**:
    - font family, size, weight and line height
    - padding, border width and radius
    - background, text and border colours, resolved to their token names when they match one
    - min height and gap
  - Writes **`tests/fixtures/component_specs.json`**, the same shared-fixture pattern as
    `session_op_cases.json`.
- **Native codegen, `apple/scripts/generate-component-specs.mjs`** → `FractalDesign/ComponentSpecs.swift`:
  - Typed constants per component and variant, e.g. `Spec.Button.secondary.sm.fontSize`.
  - Colours by token name, so both themes follow `Tokens.json`.
- **Web debt:** where a component's measured specs vary across instances that should look the same (the
  raw `<button>` cases), it is recorded in that entry's `webDebt`, not "fixed" on iPhone.

### 3. Native primitives: one per web primitive, built from the contract

- **New `FractalUI/Primitives/`**, 1:1 with the web primitives:
  - `FGButton` (variant × size), `FGBadge`, `FGInput`, `FGTextArea`, `FGSelect`, `FGSwitch`,
    `FGCheckbox`, `FGRadio`
  - `FGModal` (from `WebModal`), `FGBottomSheet` (from `BottomSheet`), `FGToggleTabs`,
    `FGSidePaneHeader`, `FGSelectableCard`, `FGEmptyState`, `FGStepContainer`, `FGSectionHeader`
  - `FGHeaderButton`, `FGMobilePageFooter`, `FGIconButton`, `FGDropdownMenu`, `FGTooltip`
- **Each takes its sizes and colours only from `ComponentSpecs`**: no literals.
- **Consolidate:** the five button styles, `WebCheckbox`, `WebTextField`, `SettingsSelect`, `ChipStyle`,
  `Indicator` and similar become thin aliases, then are removed as screens migrate.
- **Native literal ratchet:** a new check, `apple/scripts/check-native-literals.mjs`, modelled on the web's
  `client/scripts/maintainability-audit.mjs` caps.
  - It counts `Metric.font(size:`, numeric `.padding(`, `cornerRadius:` and `Color(hex:` literals per
    file in `FractalUI`.
  - It fails if any file's count rises.
  - Budgets are stored in `apple/literal-budget.json` and tighten as screens migrate.

### 4. Measurement: automated, per component and per screen

- **Native gallery:**
  - A `ComponentGalleryView`, shown only under `--ui-testing --gallery`.
  - Renders the same specimens with matching accessibility identifiers.
  - An XCUITest (`GalleryCaptureTests`) captures each element.
- **Diff, `apple/scripts/component-diff.mjs`:**
  - Pairs web element screenshots (Playwright, 3×) with native ones by gallery id.
  - Normalises size, then scores with `pixelmatch` (a new dev dependency, with `pngjs`) under a tolerance
    for font antialiasing.
  - Also compares **measured geometry**: element size and text-box insets from the web's bounding boxes
    against XCUITest frames, which catches spacing drift that pixels blur.
  - Writes the scores into the catalogue.
- **Screens:**
  - The existing `parity-capture.sh` / `parity-web.mjs` / `ParityCaptureTests` pairs gain the same diff.
  - Each screen surface (the sweep manifest ids) gets a score.
  - Both pages and the report run in light and dark, at 390 and 440.
- **Ratchet in CI (your choice):**
  - The job fails only if a component's or screen's score drops below its recorded score, or a new web
    component arrives without an entry.
  - Improvements raise the recorded score automatically (`--update` on a passing run).
  - The macOS runner does the native side; the web side runs where the sweep already does.

### 4b. Interaction-revealed surfaces: one recipe, two runners

- **`tests/fixtures/surface_recipes.json`:** for every overlay, how to reach it, written once in a neutral
  vocabulary:

  ```json
  { "id": "goal.options.move", "start": "/goals?goal=sweep-goal-ii-v-i",
    "steps": [{ "tap": "goal.footer.options" }, { "tap": "goal.options.move" }],
    "ready": "goal.move.search", "themes": ["light","dark"] }
  ```

  Steps: `tap`, `type`, `swipe`, `longPress`, `scrollTo`, `wait`.
- **Runners:**
  - A Playwright runner (extending the sweep) and a single generic XCUITest (`SurfaceRecipeTests`) both
    interpret the same file.
  - So there are no per-surface tests to maintain on either side.
- **Stable shared targets:**
  - Recipes address elements by **id**, not by text.
  - The web adds `data-parity-id`; native adds the same string as an `accessibilityIdentifier`.
  - Ids are namespaced `screen.area.element`.
- **Coverage, `check-components`:**
  - Every `overlay` entry has a recipe (or is `web-only` with a reason).
  - Every recipe id resolves on web; native resolution is checked by the nightly run.
- **First pass seeds roughly 60–80 recipes from the inventory:**
  - all 25 `components/modals/*`
  - Goal Detail options sub-views, Program options, day and block forms
  - Session Detail menus (activity "···", tags, goal link, time adjuster)
  - filter panes, pickers, settings sections, confirms, toasts

### 4c. Knowing where the iPhone falls behind (web and Mac first)

- **Verification stamp:** each catalogue entry and recipe records `verified`:
  `{ "commit": "…", "webHash": "…", "specHash": "…", "score": …, "date": "…" }`.
  - `webHash` covers the component file, its CSS module and (for screens and overlays) the files it
    imports.
  - `specHash` covers its extracted specs, so a change to shared CSS or tokens that alters its look also
    counts.
  - The stamp is written only when the native side passes the diff.
- **`npm run parity:behind`** (fast and local; hashing, no captures) lists:
  - **stale:** web changed since `verified`, with the `git log` of those web files since that commit;
  - **missing:** new web components, routes, surfaces or recipes with no native match;
  - **orphaned:** native pieces whose web counterpart was removed.

  Results are grouped by screen and ranked by used-by count, so the most visible gaps come first.
- **In CI, never blocking web-first work:**
  - Every PR that touches web UI gets a step summary: "This change puts iPhone behind on: Goal Detail
    options, FGButton (secondary)".
  - The parity report has an "iPhone is behind" section with the same list and the web-side diffs.
- **Optional release gate:** before an iPhone release, the behind-list must be empty for `primitive` and
  `screen` entries, or waived in the catalogue with a reason.
- **Behaviour drift:** already covered. Shared fixtures regenerate from the web helpers, and native tests
  fail when they change.

### CI cost: tiered, so most pushes add seconds, not minutes

| Tier | When | What | Cost |
|---|---|---|---|
| 0 | Every push | `check-components`, `check-parity`, `check-native-literals`, `parity:behind` summary. Node only, hashing and parsing, no builds | < 30 s on the Linux runner |
| 1 | PRs that change a catalogued component (web or native) | **Affected-only:** the catalogue maps changed files to their gallery specimens and recipes. One Playwright run and one XCUITest launch capture just those, light and dark at 390, then diff and ratchet | ~5–8 min on macOS, skipped entirely otherwise |
| 2 | Nightly, and before an iPhone release | Full gallery, every screen and every recipe, both themes, 390 and 440. Publishes the report Artifact, refreshes the behind-list, and opens an issue on regression | ~25–40 min, off the PR path |

**Efficiency measures:**
- **Reuse builds:** the web `dist` built by the existing frontend job, and cached DerivedData for the app
  and UI-test bundle (`build-for-testing` once, `test-without-building` per tier).
- **One launch per platform:**
  - The gallery is a single scrolling page or screen, captured element by element.
  - Recipes run back to back in one app launch, resetting through deep links rather than relaunching.
- **Specs re-extracted only when needed:** when `specHash` inputs change (CSS modules, tokens, atoms).
- **Themes:** switched in place (web `colorScheme`; `simctl ui appearance` between batches), not a second
  build.
- **Lighter PR runs:** 440 pt and dark-only pixel diffs run nightly; PR tier 1 does light pixels plus
  geometry for both themes.

### 5. Enhancements: iPhone improvements on top of a protected baseline

- **Declared in the catalogue entry**, e.g.
  `{ "id": "haptic-complete", "kind": "affordance", "reason": "...", "approved": "2026-12-..." }`. Two kinds:
  - **`affordance`:** no change to the contract's look at default settings. Examples: haptics, swipe and
    context actions, pull to refresh, the system date and time pickers, sheet detents, keyboard types,
    Dynamic Type growth, VoiceOver labels. Allowed freely once declared.
  - **`deviation`:** a visible change from web, e.g. a native list style. It needs explicit approval and is
    shown in the report beside the web baseline.
- **Behind an `Enhancements` switch** (FractalFeatures, on by default):
  - The gallery, parity captures and diffs run with it **off**, so the baseline is always measured, however
    many enhancements accumulate.
  - A `--enhancements` capture shows the improved state for review.
- **Order of work:** an enhancement may only be added to a component whose status is `matched`. Baseline
  first, always.

### 6. Process for any agent doing parity work

New section in `apple/PARITY.md` (and referenced from `CLAUDE.md`):

1. Before building a screen, list its web components from the catalogue (`catalog-components.mjs --screen
   <route>` prints the tree).
2. Build only from `FractalUI/Primitives`. A missing primitive is added first, with its gallery specimen and
   spec, never inline.
3. Run `component-diff` for touched components and the screen capture diff. No score may drop.
4. Tag new native views with `// @web …`. Run `check-components`, `check-parity` and
   `check-native-literals`.
5. Enhancements: declare them in the catalogue, implement them behind the switch, and capture both states.

### Order of work

Most efficient order: cheap static structure first, so the behind-list and coverage gaps are visible from
day one; then the primitives, which fix drift everywhere at once; then the expensive captures.

| Step | What | Done when |
|---|---|---|
| A | Catalogue generator and file (with `overlay` detection), `@web` markers on existing native views, `check-components` and `parity:behind` as tier 0 in CI | Every one of the ~465 web components is classified; the behind-list prints |
| B | Web gallery for primitives, spec extraction, Swift codegen | `component_specs.json` and `ComponentSpecs.swift` generated for all primitives, both themes |
| C | `FractalUI/Primitives` from specs; native gallery; component diff, report and verification stamps; tier 1 job | All primitives `matched` at or above threshold in light and dark; stamps written |
| D | Surface recipes and `data-parity-id` / identifiers for the 60–80 overlays; the two recipe runners; tier 2 nightly | Every overlay captured on both sides and scored |
| E | Literal ratchet; migrate screens and overlays onto primitives, highest-traffic first (Session Detail, Goals, Sessions, Programs) | Literal budgets falling each pass; screen and overlay scores ratcheting |
| F | Composites into the gallery (cards, rows, pickers) | Composites scored |
| G | Enhancement switch and the first declared enhancements | Baseline captures unaffected; report shows both states |

Each step ends with the report published (private Artifact) for your review.

## Critical files

- **New, scripts:**
  - `client/scripts/catalog-components.mjs`, `client/scripts/extract-component-specs.mjs`
  - `apple/scripts/check-components.mjs`, `apple/scripts/generate-component-specs.mjs`,
    `apple/scripts/component-diff.mjs`, `apple/scripts/parity-report.mjs`,
    `apple/scripts/check-native-literals.mjs`
- **New, data:** `apple/components.catalog.json`, `apple/literal-budget.json`,
  `tests/fixtures/component_specs.json`, `tests/fixtures/surface_recipes.json`
- **New, runners:**
  - `client/e2e/parity/recipes.spec.js` (Playwright, reading the recipes)
  - `apple/App/UITests/SurfaceRecipeTests.swift` (one generic test)
  - `client/scripts/parity-behind.mjs` (`npm run parity:behind`)
- **CI:** tier 0 added to the existing lint job; a path-filtered macOS tier 1 job; a nightly tier 2
  workflow.
- **New, web:** `client/src/pages/ComponentGallery.jsx`, registered in `client/src/AppRouter.jsx` only when
  `VITE_COMPONENT_GALLERY`
- **New, native:**
  - `apple/FractalKit/Sources/FractalDesign/ComponentSpecs.swift` (generated)
  - `FractalUI/Primitives/*.swift`, `FractalUI/Gallery/ComponentGalleryView.swift`
  - `apple/App/UITests/GalleryCaptureTests.swift`, the `Enhancements` switch in FractalFeatures
- **Changed:**
  - `apple/PARITY.md` (process section, link to the catalogue)
  - `apple/scripts/check-parity.mjs` (cross-check with the catalogue)
  - `apple/scripts/parity-capture.sh` (diff and scores)
  - `CLAUDE.md` (pointer to the process)
  - CI workflow (new checks)
  - Existing native components (`FractalUI/Components/*`, the five button styles), which become aliases,
    then are removed
- **Reused:**
  - `client/scripts/export-design-tokens.mjs` → `FractalDesign/Tokens.json` / `Tokens.swift`
    (`Metric`, `Palette`, `ThemeColor`)
  - the sweep manifest `client/e2e/sweep/manifest.js` and the showcase seed for data
  - `parity-capture.sh`, `ParityCaptureTests.swift`, `parity-extras.mjs`
  - the ratchet pattern from `client/scripts/maintainability-audit.mjs`
  - the shared-fixture pattern from `client/scripts/export-shared-model-cases.mjs`

## Verification

- **Catalogue check:**
  - `node apple/scripts/check-components.mjs` passes, with every web component classified.
  - Deleting a web component, or adding one without an entry, makes it fail. Tested with a scratch file.
- **Spec pipeline:**
  - `npx playwright …extract-component-specs` regenerates `component_specs.json` unchanged on a clean tree.
  - The Swift codegen output compiles, and `swift test` gains a `ComponentSpecsTests` suite that checks each
    primitive's resolved metrics against the fixture.
- **Diff:**
  - Run the web and native galleries plus `component-diff.mjs`.
  - Every primitive scores at or above threshold in light and dark at 390 and 440.
  - A deliberately altered primitive (one padding changed) lowers its score and fails the ratchet.
- **Screens:** `parity-capture.sh` writes scores for every native screen, and the report renders.
- **Overlays:**
  - Every recipe runs on both platforms (nightly) and produces a scored pair.
  - Removing a native identifier makes that recipe fail with a clear "target not found".
- **Behind-list:**
  - Change one web component's CSS on a scratch branch: `npm run parity:behind` lists it as stale, with the
    web diff.
  - Add a web modal: it is listed as missing, and `check-components` reports the missing recipe.
- **CI time:**
  - A docs-only or backend-only PR runs only tier 0 (measured under 30 s).
  - A PR touching one atom runs tier 1 for just its specimens.
  - Record both timings in the plan record.
- **Literals:** `check-native-literals.mjs` passes, and adding a literal to a migrated file fails it.
- **Enhancements:** captures with the switch off match the recorded baseline; with it on, the report shows
  the declared differences.
- **Regression:** `swift test`, the XCUITest journeys, `./run-tests.sh frontend` and the visual sweep all stay
  green.

## Progress

### Step A: catalogue and tier 0 (done, 2026-11-30)

- `client/scripts/catalog-components.mjs` → `apple/components.catalog.json`: 481 components (51 partial,
  403 missing, 27 web-only), 58 overlays detected.
- `apple/scripts/check-components.mjs` and `apple/parity-backlog.json`, `npm run parity:behind`. These run in
  frontend CI (with a PR step summary) and Apple CI, in about 0.3 s.
- `/// @web` markers where two native types claimed one web component; process section in `apple/PARITY.md`.

### Step B: gallery, specs and Swift codegen (done, 2026-11-30)

- **Gallery:** `client/gallery.html` + `client/src/gallery/` (162 specimens across 65 primitives).
  - Changed from the plan: a separate HTML entry served only by the Vite dev server, not a `/__gallery`
    route behind `VITE_COMPONENT_GALLERY`. It needs no sign-in, app providers or backend, and production
    builds can't include it (checked: `dist/` has no trace of it).
- **Extraction:** `client/scripts/extract-component-specs.mjs` → `tests/fixtures/component_specs.json`.
  - Runs at 390pt, 3× and touch (`pointer: coarse`), in light and dark, in about 20 s.
  - Each colour is named by the token the matching CSS rule declares; literal colours keep their exact
    light and dark values.
  - Kept deterministic: animations are off, and the page clock is fixed and paused, so LoadingState's
    time-based escalation can't shift the layout. `--check` reproduces the file byte for byte.
  - Screenshots (`--shots`) are captured one specimen at a time: the whole gallery at 3× is taller than
    Chromium will capture.
- **Staleness:** each component's spec carries a source hash (its file, CSS and everything it renders, plus
  the tokens and global CSS).
  - `check-components` warns on a stale spec, and fails with `--strict` (Apple CI only), so web-first
    changes aren't blocked.
  - `parity:behind` lists the specs to re-measure.
- **Swift:** `apple/scripts/generate-component-specs.mjs` → `FractalDesign/ComponentSpecs.swift` (typed
  constants, e.g. `ComponentSpecs.buttonSecondarySm`).
  - Its types are in `ComponentSpec.swift`: `SpecBox` and `SpecColor`, a ShapeStyle with both themes.
  - `ComponentSpecsTests` holds the Swift to the fixture, and every named colour to `Tokens.json`.
- **Catalogue:** each component's `gallery` lists its specimens; a primitive with none is a `specimen:` gap.
  - Five remain: Modal, ModalBackdrop, DropdownMenu, Tooltip and ResponsiveSidePane. They appear only on
    interaction and are captured by step D's recipes.
- `npm run parity:specs` runs extraction, codegen and the catalogue update together.

### Step C: primitives, native gallery, diff and tier 1 (first batch, 2026-11-30)

- **Primitives** in `FractalUI/Primitives`, every size and colour from `ComponentSpecs`:
  - Button, IconButton (with CloseButton and RemoveButton), HeaderButton (with SidePaneHeaderButton), Badge,
    Switch, Checkbox, Input/TextArea, ViewToggleTabs, Card, SelectableCard, EmptyState, Typography.
  - Line icons are drawn from the web's own SVG paths, generated as `WebIcons`.
- **Parity rules learned, now in `specFrame` and `specText`:**
  - Borders take space (border-box).
  - The web's line height is applied as half-leading, negative when it's tighter than the font's own.
  - Single-line controls take their height from the spec.
  - Opacity is applied to a composited group, as CSS does.
  - Buttons use a bare style, because `.plain` dims disabled content a second time.
- **Native gallery:** `FractalUI/Gallery` and `App/Sources/GalleryCapture.swift`.
  - Changed from the plan: a Debug build launched with `--gallery` renders each specimen itself, at 3× in
    sRGB in both themes, so no XCUITest is needed. `apple/scripts/gallery-capture.sh` takes about 10 s
    after the build.
  - The capture must be sRGB: the default Display P3 shifted every colour.
- **Diff:** `client/scripts/component-diff.mjs` (pixelmatch and pngjs; in `client/` because pixelmatch is
  ESM-only).
  - Geometry passes within 1 pt; pixels pass at 0.93 or above.
  - Scores ratchet in `apple/component-scores.json`. Verified: adding 2 pt of padding to buttons fails it.
- **Web capture fixes:** specimens are captured on whole pixels (a fixed-height id label, inline controls as
  flex items), one at a time.
- **Result:** all 86 iPhone specimens match.
  - 14 components are verified as `matched`, and 24 backlog gaps closed (258 remain).
  - Lowest score 0.938 (small badges, from text anti-aliasing); median 0.989.
- **Consolidation:** existing screens now draw through the primitives.
  - `AppButtonStyle`, `SmallButtonStyle`, `HeaderButton`, `SettingsSwitch`, `ToggleTabs` and `FormField` are
    thin wrappers.
  - Program Calendar and Manage Activities use the header tabs; Appearance uses the compact tabs, as on the
    web.
  - `GhostButtonStyle`, `GroupButtonStyle` and `ChipStyle` remain, for step E.
- **Tier 1:** Apple CI's `iphone-app` job.
  - It reuses its test build (`-derivedDataPath`), captures both galleries and runs the diff (about 1–2 min).
  - On failure it uploads the diff strips.
- **Report:** `npm run parity:report`, published as a private page.
- **Still open in C:** 76 web specimens with no iPhone primitive yet, for example LoadingState, icons as
  their own specimens, GoalIcon, Spinner, ActionToast, SectionHeader, MetaField, PageHeader and
  MobilePageFooter.
- **Journeys:** `testRunASessionOfflineThenReconnect` and `testMarkAProgramDayComplete` fail. They fail the
  same way on the last commit without these changes; the other UI tests pass.

### Step C: second batch (2026-11-30)

- **New primitives:** Spinner, LoadingState (with the web's 200 ms delay and 4 s "Still loading…"),
  StatusState, Select, TextArea, ModalBody, ModalFooter, StepContainer, MetaField, SectionHeader, and
  DeleteButton, AddItemButton and SidePaneHeaderButton through `FGSpecButtonStyle`. Also CardCornerAction.
- **Gallery coverage:** the line icons (`FGIcon`), GoalIcon, DisclosureButton and the template type pill.
- **Existing views now in the gallery and drawn from specs:**
  - CompletionCheckBadge: the in-progress ring is the web's 18 pt and holds still in captures.
  - TemplateNameBadge: the web's five sizes (`sm`, `feed`, `md`, `lg`, `xl`); Templates uses `md` as on the
    web.
  - TagBadges: pill radius and the web's padding.
- **Measurement fixes:**
  - **Rendered weights:** the extractor records the weight that draws (CSS font matching over the loaded
    faces). The app loads DM Sans at 400–600, so the template and SMART badges' declared 700 renders at 600.
    Recorded as `fontWeightDeclared`, as web debt.
  - **Part positions:** parts carry their x/y within the specimen, and layouts use `space(to:)`. Subtracting
    heights had put a TextArea's label under its field.
  - **Theme context:** the web gallery renders inside ThemeProvider, so contrast-adapted colours match the
    app.
  - **Inline specimens** are top-aligned for capture rather than made flex items, which changed a select's
    layout.
  - **Native capture:** SwiftUI reports each specimen's laid-out size; the gallery measures at natural
    height.
- **Result:** 137 of 140 iPhone specimens match. 42 components are verified `matched`, and the backlog is down
  to 214 gaps.
- **Near misses** (0.91–0.93): Select, and TemplateNameBadge at `feed` and `md`. In each, small text sits
  about a pixel differently.
- **Still to build:** SidePaneHeader (the native one has a different API), MobilePageFooter (a fixed bar,
  wider than the gallery), PageHeader, ActionToast, SmartBadge, GoalNameBadge, ProgramName, Linkify,
  PanningText, TagChipPicker, FilterPickerField, Radio, BrandMark, StorageProviderIcon and the info icon.
- **Journeys:** as before, all pass except the two that already failed.

### Step C: third batch (2026-11-30)

- **New primitives:** SidePaneHeader, PageHeader (phones hide its subtitle, as the web does),
  MobilePageFooter, SheetHandle, ActionToast, SmartBadge, GoalNameBadge, TagChipPicker, Radio, Linkify,
  ProgramName and PanningText (the web's pan timing; still when motion is reduced).
- **Existing views now drawn through them:** the filter pane's header, FilterPickerField, the page footer,
  the bottom sheet's handle, and Goal Detail's SMART badge.
- **Icons:** the generator now exports `atoms/AppIcons.jsx` too, converting circles and rectangles to paths.
  That's 34 web icons in `WebIcons`.
- **Fixes found by measuring:**
  - Letter spacing was never applied. It is now, so the headings' tighter tracking and the SMART badge's
    0.5 pt spacing match.
  - Inline text (links, program names) is as tall as its text, not the line.
  - The radio is Chrome's own drawing: ring, gap and dot, in Chrome's form-control colours, since no token
    sets them.
  - A sheet handle's wide touch area made the web gallery wider than the phone. The gallery now clips
    sideways overflow.
  - Parts the phone layout hides aren't recorded.
- **Result:** 158 of 161 iPhone specimens match. 59 components are verified `matched`; backlog 200 gaps.
- **Left without a native specimen:** BrandMark, StorageProviderIcon (bitmap logos), the up/down inheritance
  arrow, and CompletionInProgressIcon on its own (it's measured inside CompletionCheckBadge). Each is used at
  most once.
- **Primitives, apart from the overlays:** all but those four have an iPhone version. Next is step D: the
  overlays and their surface recipes.

### Dropdowns and program-day marks (2026-11-30)

- **`FGDropdown`:** an anchored panel with the web's placement (the trigger's left edge, just below it,
  above when there isn't room, kept inside the screen; a tap outside closes it). SwiftUI's popover draws an
  arrow callout the web doesn't have.
- **Rebuilt on it, with the web's measurements:** the fractal switcher (rows with no dividers, 13pt uppercase
  names) and the program day status menu ("Manual complete" wording, 44pt options).
- **ProgramStatusMark** redrawn as ProgramDayStatusMark: system-font ✓/✗, the web's rest moon paths,
  scheduled ring, sizes sm 14 / md 21.
- **Tokens:** shadow tokens (`--shadow-sm` to `--shadow-xl`, both themes) exported to Tokens.json;
  `TokenShadow` applies them.
- **Journeys:** both long-failing journeys pass.
  - The day status trigger and the header's session button now have the web's accessible names.
  - The program-day journey checks the day's status as the web shows it.

### Steps D, E and F: first pass (2026-11-30)

**D: overlays**
- **Specs:** gallery specimens for the open Modal (card, sheet, fullscreen), ModalBackdrop, DropdownMenu and
  the ResponsiveSidePane sheet. Only Tooltip is left (it needs focus to show).
- **Native shells, from the specs:**
  - `.fgModal` with `FGModalPanel`, `FGModalBackdrop` and `FittingScroll`. About 20 `WebModal` forms moved
    off iOS sheets onto it.
  - `WebModal` itself is rebuilt from the measured chrome. `DeleteConfirmView` is now a `WebModal`, as the web's
    DeleteConfirmModal is.
  - `FGDropdownMenu`, and `FGSheetPanel` for the bottom sheet.
- **Surface recipes:** `surface_recipes.json` (8 recipes), the web runner, `SurfaceRecipeTests`, and
  `surface-diff.mjs`.
  - Web overlays carry `data-parity-surface`.
  - 12 of 16 recipe × theme surfaces sit and size as on the web.
  - Left: the day status menu's y offset (the day sheet's own layout), and Saved Analytics' contents.
- **Findings:**
  - Sessions and Notes links opened the embedded web; they now route to the native screens.
  - The web has no Query Console on phones, but the app shows one.
  - The app's "+ Split" is "Split panel" on the web.
  - The web's Programs sidebar is a second bottom-sheet implementation beside ResponsiveSidePane (web debt).

**E: hand-set sizes**
- `check-native-literals.mjs` ratchet in both CIs.
- Literals that equal a design token were replaced by the token, with no visual change: 3,031 → 1,529.
- The rest (off-scale values) go as screens move onto primitives.

**F: composites**
- Specimens for ProgramDayStatusMark, SettingsSection, StepHeader (now `FGStepHeader`, used by Create Session),
  ChartLoading, ChartError, ChartTitle, CompletionButton, ActivitySummaryRail (compact as on activity cards)
  and MarkdownNoteContent.
- SettingsSection and SettingsRow are drawn from the spec.
- 173 of 178 iPhone specimens match. 65 components are verified; backlog 186 gaps.

**Audits sign in once**
- The browser runs and the sweep's setup share the saved session.
- UI tests keep theirs between launches, and the recipes open straight at their page.
- The sign-in journey uses an unsaved session.

### Second pass on D and E (2026-11-30, later)

- **Day sheet note bar:** it sat in the home-indicator curve. `BottomSheet` now insets its contents by the
  bottom safe area, as the web sheet's `padding-bottom: env(safe-area-inset-bottom)` does. Every sheet with a
  docked footer benefits.
- **Recipes:** 14 now; 22 of 28 recipe × theme surfaces match. Added: Program Options, Notes and Analytics
  filter sheets, the Manage Activities Create menu, and the activity and template delete confirms.
- **Manage Activities "Create":** was a system `Menu`. It's now the web's primary header button with an
  `FGDropdown` holding an `FGDropdownMenu` of described options, placed like useAnchoredPortalPosition
  (280pt, right edges aligned, 8pt margin; `FGDropdownAlign`).
- **Activity, group, circuit and template deletes:** were system alerts. They're now the web's
  DeleteConfirmModal (`DeleteConfirmView` in `.fgModal`), with its spacing.
- **Fixes to the tools:**
  - The native runner scrolls an off-screen element into view before tapping it.
  - Both runners merge partial runs (`--only`, `RECIPES_ONLY`).
  - The diff reports only recipes still in the file.

### Third pass on D and E: open recipes, 390pt device support, `.fgModal` completion, and literal migration (2026-11-30, later)

- **Shared device configuration (`client/scripts/lib/parityDevices.mjs`):**
  - `PARITY_DEVICE` (or `GALLERY_DEVICE`, default `iPhone 17 Pro`) now drives `surface-recipes.mjs`,
    `surface-capture.sh`, and `surface-diff.mjs` together (e.g. `iPhone 16e` / `iPhone 12` at 390×844 with
    47pt top / 34pt bottom safe area).
  - Fixed two script bugs: `surface-recipes.mjs` now computes local date (not UTC `toISOString()`) for
    `tap.day: "today"`, and `surface-capture.sh` resolves relative output paths before `cd apple/App`.
- **Closed all three open surface recipes (28/28 of the original 14 recipes match on iPhone 17 Pro):**
  - `programs.day-status`: fixed `ProgramDaySheet` header padding/height (`16pt` padding, `44pt` Collapse
    button, `18pt` title), scroll body padding (`18/16/28pt`), card padding (`16pt`), block-label line height,
    and `dayStatusMenu` border-box padding.
  - `analytics.saved`: rebuilt `SavedAnalyticsSheet` to match `AnalyticsViewsModal`'s mobile catalog/preview
    flow (filter segments `All | Views | Dashboards | On goals | Pinned`, row line heights and border-box
    padding, `.fg` buttons).
  - `programs.options`: moved `ProgramsView`'s `.sheet(item: $sheet)` onto `.fgModal` and rebuilt
    `ProgramOptionsSheet` (plus the other 6 `ProgramSheet` modals in `ProgramForms.swift`) as `WebModal`s
    (with `WebModal.usesModalBody: false` for direct-body modals like `ProgramOptionsModal`).
- **Moved all remaining non-system `.sheet` presentations onto `.fgModal`:**
  - `ProgramsView.swift`, `GoalChartsCarousel.swift`, `SessionActivityCard.swift`, `SessionTagEditor.swift`
    (`TagPicker`, `GoalLinkPicker`), `CircuitRunCard.swift` (definition editor and `CircuitTagPicker`), and
    `SyncIndicator.swift`. Zero non-system `.sheet` calls remain in `FractalUI`.
- **Expanded overlay recipes (14 → 24 recipes, 48 recipe × theme surfaces):**
  - Added 10 recipes (`activities.manage-metrics`, `activities.manage-tags`, `activities.create-activity`,
    `activities.create-group`, `activities.create-circuit`, `programs.edit-program`, `programs.delete-program`,
    `programs.create-program`, `programs.add-block`, `settings.modal`).
  - `programs.edit-program` matches immediately (30/48 surfaces match on iPhone 17 Pro; 30/30 of the 15
    passing recipes also match on `iPhone 16e` at 390×844).
  - New recipes surfaced concrete sizing gaps on the remaining 9 modals (and confirmed `SettingsView` is
    pushed on `NavigationStack` rather than `.fgModal`).
- **Literal migration (Step E):**
  - Migrated `NotesFilterPane.swift` (73 → 0 literals, adopting `FGModalBackdrop`, `FGModalPanel`,
    `FGModalFooter`, `.fg`, and named `NotesFilterWeb` CSS metrics) and `ProgramsView.swift` (197 → 162).
  - Total native literals: 1,529 → 1,418 across 41 files; parity backlog: 183 → 174 gaps.

### Fourth pass on D and E: closing 9 overlay modals, 9 new recipes, and literal migration (2026-11-30, later)

- **Closed all 9 failing overlay recipes from the third pass (48/48 of the 24 third-pass recipes now match):**
  - `settings.modal`: added optional custom `size: ((CGSize) -> CGSize)?` to `FGModalHost`/`.fgModal` and
    `SettingsView.modalSize` (`SettingsModal.module.css` 800/620/32), and presented `SettingsView` in `.fgModal`
    from `AppHeader` and `SelectionView` (keeping `Route.settings` for `?settings=` deep links).
  - `activities.manage-metrics`, `activities.manage-tags`, `activities.create-activity`,
    `activities.create-group`, `activities.create-circuit`: extended `WebModal` with
    `secondaryTitle`/`primaryVariant`/`footerFill` and rebuilt all 5 activity modals in `ActivitySheets.swift`
    on `FGTextField`, `FGSelect`, `FGCheckboxStyle`, `FGRadioStyle`, `FGBadge`, `FGModalFooter`,
    `DeleteConfirmView`, and `.fg(...)` buttons.
  - `programs.delete-program`, `programs.create-program`, `programs.add-block`: rebuilt `ProgramFormSheet`,
    `BlockFormSheet`, and `DeleteProgramSheet` in `ProgramForms.swift` to match web layout/spacing, and wired
    `programs.add-block` via `Show Sidebar` → `New block` (with matching accessibility labels).
- **Added 9 new overlay recipes (24 → 33 recipes, 66 recipe × theme surfaces):**
  - Added `data-parity-surface="modal"` to `GoalDetailModalRenderSurface.jsx` and `ActivityPickerModal.jsx`,
    and `.paritySurface("modal")` to `PickerDialog` and `GoalDetailView`.
  - Added `notes.filter-activity`, `notes.filter-goal`, `notes.create-filter`, `sessions.filter-activity`,
    `sessions.filter-goal`, `sessions.delete`, `goals.detail`, `goals.detail.options`, `goals.detail.edit`.
  - Closed 7 of the 9 immediately: aligned `PickerDialog` padding/height (`notes.filter-goal`,
    `sessions.filter-goal`), `SavedFilterDialog` body height (`notes.create-filter`), moved `SessionsView`
    delete confirmation from `.alert` to `DeleteConfirmView` in `.fgModal` (`sessions.delete`), and extended
    `GoalDetailView`'s container under the bottom safe area while padding its content above the home indicator
    (`goals.detail`, `goals.detail.options`, `goals.detail.edit`).
  - **62 of 66 surfaces (31 of 33 recipes)** match on `iPhone 17 Pro` (402×874), and **62 of 62 surfaces**
    (all 31 passing recipes × both themes) match on `iPhone 16e` (390×844, matching iPhone 12).
  - Only `notes.filter-activity` and `sessions.filter-activity` (`ActivityPickerModal`, bottom-aligned 12pt-padded
    sheet on web vs full-height `PickerDialog` natively) remain open for the next pass.
- **Literal migration (Step E):**
  - Finished `Programs/ProgramsView.swift` (162 → 0 literals) and migrated
    `SessionDetail/SessionActivityCard.swift` (98 → 0 literals) onto tokens and named web CSS constants.
  - Total native literals: 1,418 → 1,133 across 40 files; parity backlog: 174 → 168 gaps.

## Status at a glance (2026-11-30)

| Step | State | Measure |
|---|---|---|
| A catalogue and tier 0 | Done | 481 components; backlog 168 gaps |
| B gallery, specs, codegen | Done | 189 web specimens (incl. overlays and composites) |
| C primitives, native gallery, diff, tier 1 | Done for all primitives but Tooltip | 173/178 iPhone specimens match; 65 components verified |
| D overlays and recipes | All modals on `.fgModal`; 33 recipes | 62/66 surfaces match on 17 Pro (62/62 of passing 31 on 16e/390pt); target 60–80 recipes |
| E literal ratchet, screen migration | Ratchet in CI; `NotesFilterPane`, `ProgramsView`, `SessionActivityCard` migrated | 1,133 literals (from 3,031) |
| F composites | First 9 specimens | SettingsSection, StepHeader, status mark, summary rail verified |
| G enhancements switch | Not started | |
| Tier 2 nightly workflow | Not started | Recipes run locally only |

Committed through `b89b409b` (fourth pass in working tree). See `planning/iphone-component-parity-handoff-2026-11-30.md` for how to continue.
