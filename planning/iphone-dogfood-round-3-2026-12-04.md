# Dogfood round 3 (2026-12-04): a crash, the fractal switcher, the selection screen, and Session Detail to 100%

## Context

The user's phone checks on build `2ff25cc9` turned up six items:
1. The selection screen doesn't match mobile web: the Settings and Logout buttons look different, and each fractal's "Created" date isn't centred.
2. The selection screen's fractal logo lacks the web's SMART animation (the animated goal icons the web's tree uses).
3. The header's root fractal icon doesn't switch fractals.
4. Session Detail has no grid behind it.
5. Adding an activity to a session in progress crashes the app.
6. Session Detail still needs to reach 100% parity.

### What the code shows (already investigated)

| # | Cause |
|---|---|
| 5 | Three crash reports on the phone (2026-12-04, 07:22–14:20) all trap in `FGButtonStyle.makeBody`. The add-activity modal draws `Button("+ Create Circuit").buttonStyle(.fg(.chip, size: .xs))` (`SessionDetailView.swift`). `button.chip.xs` was never measured, and `ComponentSpecs.named` (`Primitives/SpecStyle.swift`) is a `preconditionFailure`, so opening the modal crashes even in Release. A source scan found two more latent crashes of the same kind: `.fg(.link)` defaults to md and only `link.sm` exists. They are the date field's "Clear" (every `FGDateField`) and Session Detail's "Clear scope". |
| 3 | The switcher sets `path = [goals(otherRoot)]` after the dropdown closes. The stack's destination is `MainPages(route:)`, whose `@State visited/shown` SwiftUI keeps for the same position in the stack, so it goes on showing the old fractal. |
| 4 | `SessionDetailView` paints `Palette.appBackground` behind its scroll view, while every other page uses `.gridPaper(spacing: lg)`. On a phone the web's `.content-container` is a 16-pt grid, Session Detail included. |
| 1 | Native `SelectionView` differs from `Selection.module.css` in three places. **Welcome line:** native is "Welcome, name" (md, secondary); the web's `.welcomeText` is xs, weight 800, 2-pt letter-spacing, uppercase and muted. **Profile buttons:** native are capsules in xs bold; the web's `.profileButton` has an sm radius, min-height 40, padding 6/20, and 2xs at weight 800. **Card:** native left-aligns the footer; the web's `.card` is `text-align: center`, with `.cardFooter` full width. The delete × and the card's inner layout also differ. |
| 2 | `SelectionModel` reads `is_smart` only; the web's `isSMART` also reads `attributes.is_smart` and otherwise computes it. Native `GoalIcon(animated:)` (`FractalDesign/GoalIcon.swift`) only rotates. The web's `AnimatedGoalIcon.jsx` (425 lines) animates per shape: a ripple tunnel of the secondary colour for most shapes, the square's growing fractal sequence, the triangle's centre growth, the twelve-point star's counter-rotating squares, the globe's meridians, and the illusion shapes (`goalIcons/IllusionIconBody`). The same component drives the tree's nodes, so the Goals tree is affected too. |

### Already done in my worktree (uncommitted, building)
- **#5:**
  - The selector's own "+ Create New Activity Circuit" action in circuits mode replaces the stray chip, as the web's `ActivitySelectorPanel` does (`FGActivitySelector.onCreateCircuit`).
  - `FGButtonStyle.spec` falls back to the variant's sm.
  - `ComponentSpecs.named` falls back to a specimen of the same family in Release (`assertionFailure` in Debug).
  - The two `.fg(.link)` crashes are fixed.
  - New `SpecCoverageTests`: every enum case of every primitive has its specimen.
  - `check-native-reuse.mjs` fails on any `.fg(…)` or `.fgIcon(…)` combination that was never measured.
  - New journey `testAddAnActivityToARunningSession` (running now).
- **#3:** `MainPages(...).id(route.mainPageRootId)`, so each fractal gets its own kept pages.
- **#4:** `.gridPaper(spacing: lg)` behind Session Detail's scroll view.

## Grade: where things stand

| Area | Grade | Why |
|---|---|---|
| Stability | **D** | A core action crashed in Release. Specs are looked up by string with a trap, and nothing checked the combinations used (now fixed, but not yet landed or on the phone). |
| Navigation shell | **C** | The tab switch is right, but the fractal switch silently fails; there's no journey for it. |
| Selection screen | **C−** | Never measured: no page capture, no recipe. The header, buttons and cards drifted from the web. |
| Animated goal icons | **D** | Rotation only; the web's per-shape animations aren't ported. SMART detection is narrower than the web's. |
| Session Detail | **B−** | About 75–80%. The screen is now measured; the remaining offsets and missing features are listed in `agent-prompt-9`. |
| Dogfood loop | **B** | Crash logs are pulled from the phone. New guards come with each fix, but no journey covered adding an activity, which hid the crash. |

**Overall: C+.** Parity has moved quickly, but two silent failures and a crash reached the phone because the flows behind them weren't exercised.

## S+ plan

### Split
- **Me (shell, design primitives, tree canvases, scripts):** items 1–5, plus the guards that keep each fixed.
- **The other agent (Session Detail, recipes, web):** item 6. This is `agent-prompt-9` (already written), plus an addendum to rebase onto my fixes and to cover what they touched. They work in parallel; nothing in either list overlaps except the files named in the addendum.

### Step 1: land the fixes (me, now)
1. **Verify:**
   - the new journey `testAddAnActivityToARunningSession`;
   - a new journey `testSwitchFractalFromTheHeader`: create a second root through the API, open Goals, use the switcher, expect the other fractal's tree, then delete the root;
   - the full journeys, `swift test`, the ratchets, and a recipe and page capture of Session Detail showing the grid.
2. **Log** the three items in `apple/dogfood.md`, each with its guard.
3. **Commit and install on the phone** (asking first, as usual).

### Step 2: the selection screen, measured then matched (me)
1. **Measure it:** add `selection` to the page captures (`ParityCaptureTests` and the web sweep), and a `selection.settings` recipe for the Settings modal from this screen, so the page has frames and contents to compare.
2. **Rebuild `SelectionView` from `Selection.module.css`:**
   - the header logo and title overlay, `.welcomeText`, and `.profileButton` (on `FGSpecButtonStyle` from a new measured specimen, not hand styles);
   - `.card`, `.cardContent`, `.cardTitle`, `.cardType` and `.cardTypeIcon`, with `.cardFooter` centred;
   - `.deleteBtn` (xl ×, top/right 8);
   - `.addCard`.
   - Sizes come from specs or cited constants (the literal ratchet), and text goes through FGText.
3. **SMART:** `SelectionModel` and the header's fractal use the web's `isSMART` (`is_smart`, then `attributes.is_smart`, then the computed criteria). Port the computation into `FractalDomain` if it isn't there.

### Step 3: the web's animated goal icons (me)
1. **Port `AnimatedGoalIcon.jsx` into `FractalDesign/GoalIcon.swift`'s animated path,** shape by shape, at the web's timings (2.5 s, or 3.5 s with reduced motion):
   - the ripple tunnel (3 rings of the secondary colour, staggered, 1→20 stroke widths);
   - the square's 7-step fractal sequence (base 15, ×1.45, alternating 45°, two colour phases);
   - the triangle's centre growth;
   - the twelve-point star's counter-rotating squares (4.8 s);
   - the globe's meridian flip;
   - the illusion shapes, from `goalIcons/illusionShapes`.
   - It is drawn in one `TimelineView` + `Canvas`, so a tree of icons stays cheap. It's gated, as on the web, by animated icons being on, SMART, and Reduce Motion.
2. **Show it everywhere the web uses it:** the selection header, the Goals tree's nodes and the header switcher. The gallery gets a specimen per shape, animated.
3. **Verify:**
   - side-by-side frame captures at fixed times (web: the CSS animation paused at t; native: `TimelineView` driven at t) for each shape;
   - the speed test's Goals page stays within budget with SMART nodes animating.

### Step 4: Session Detail to 100% (other agent, in parallel)
- `agent-prompt-9` as written, plus an addendum:
  - rebase onto my landed fixes;
  - `FGActivitySelector` now has `onCreateCircuit`;
  - keep `session.*` contents passing with the grid behind the page;
  - add a recipe for the add-activity modal (`session.add-activity`), so it is measured and opened in every run.

### Step 5: continue the established parity path (me, after 2–3)
- Rerun the speed test on an idle machine and record it.
- Then go back to open times: Goals' rendering, and loading only the notes timeline that's on screen.

## Critical files
- **Crash:**
  - `apple/FractalKit/Sources/FractalUI/Primitives/SpecStyle.swift` (`named`)
  - `Primitives/FGButton.swift` (`FGButtonStyle.spec`)
  - `Components/ActivitySelector.swift` (`onCreateCircuit`)
  - `SessionDetail/SessionDetailView.swift`
  - `Primitives/FGControls.swift`
  - `apple/scripts/check-native-reuse.mjs`
  - `Tests/FractalUITests/SpecCoverageTests.swift`
  - `apple/App/UITests/JourneyTests.swift`
- **Switcher:** `Root/RootView.swift`, `Root/Route.swift` (`mainPageRootId`), `Root/AppHeader.swift`.
- **Grid:** `SessionDetail/SessionDetailView.swift`, reusing `Components/GridPaper.swift`.
- **Selection:**
  - `Selection/SelectionView.swift`
  - `FractalFeatures/Selection/SelectionModel.swift`
  - the page capture in `apple/App/UITests/ParityCaptureTests.swift` and the web sweep
  - reference: `client/src/pages/Selection.jsx` and `Selection.module.css`
- **Animation:**
  - `FractalDesign/GoalIcon.swift`
  - reference: `client/src/components/atoms/AnimatedGoalIcon.jsx` and `goalIcons/IllusionIconBody.jsx` / `illusionShapes.js`
  - the gallery specimens in `Gallery/ComponentGallery.swift`

## Verification
- `swift test`, including `SpecCoverageTests`.
- All journeys, plus the new add-activity and switch-fractal journeys, on the showcase server.
- The ratchets (literals, reuse with the unmeasured-spec check, components, web styles).
- Full recipes on both phone sizes. The `selection` page and `session.*` should match, and the grid should show behind Session Detail.
- Animated icons: per-shape frame comparison with the web.
- The speed test on the large seed, on an idle machine.
- On the phone (Release):
  - adding an activity to a running session;
  - switching fractals from the header;
  - the selection screen and its animated logo;
  - the grid behind Session Detail.
- Each dogfood row closes with its guard named.
- The plan is saved to `planning/` once approved.
