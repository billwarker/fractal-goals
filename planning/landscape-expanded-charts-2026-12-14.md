# Landscape expanded charts: iPhone lock, full-screen frame, grid-aligned axes

## Context

When you expand an analytics chart on iPhone, it should take over the screen in landscape: no app header or dock, as much room as possible for the chart, and axes that sit exactly on the app's background grid lines. Every other iPhone screen should stay portrait. Mobile web already rotates its expanded chart and snaps it to the grid (`ExpandedChartFrame` + `pageGridSnap`). On web we only fix gaps; we do **not** lock orientation (your call: leave web's rotation behaviour as-is). The lock applies to **iPhone only**; iPad keeps rotating freely.

Your screenshot shows what's wrong today on iOS:
- **No rotation.** `landscapeChart()` ([FGModal.swift:206](apple/FractalKit/Sources/FractalUI/Primitives/FGModal.swift#L206)) calls `requestGeometryUpdate`, but nothing ever tells UIKit which orientations the app allows. Info.plist allows landscape on every iPhone screen, so the request goes nowhere useful and every other screen can rotate.
- **Three different expanded surfaces.** Session Detail uses a `fullScreenCover` on `GridPaper` (no header, as you want). The side pane's chart uses a 240pt-tall `WebModal` card with the app header visible behind it ([SessionSidePane.swift:1030](apple/FractalKit/Sources/FractalUI/SessionDetail/SessionSidePane.swift#L1030)). Goal charts use a 300pt `WebModal` card ([GoalChartsCarousel.swift:195](apple/FractalKit/Sources/FractalUI/Goals/GoalChartsCarousel.swift#L195)).
- **Axes ignore the grid.** Swift Charts lays out the plot wherever its axis labels leave it. In the screenshot the y-axis sits at x≈161, between grid lines. Native has nothing like web's `pageGridSnap`.
- **Web bug.** Web's full-screen layout only switches on at `max-width: 768px`. A phone held sideways is 874pt wide, so in landscape web falls back to the desktop inline layout, with the header showing and the chart not on the page grid.

## Grade of the current state: **D**

| Area | Grade | Why |
|---|---|---|
| iOS orientation | F | The rotation request is ignored, and every screen can rotate. |
| iOS expanded surfaces | D | 3 different implementations, 2 of them small cards with the app header behind. |
| iOS grid alignment | F | No snapping at all. |
| Web expanded chart | B | Rotated full screen and grid snapping work, but phones in landscape miss the mobile layout. |
| Parity / tests | D | No shared snap maths or tests on native; no recipe covers the expanded chart. |

## Plan for an S+ result

### 1. iPhone orientation lock (one owner, enforced by UIKit)
- New `OrientationLock` in FractalUI (`Primitives/OrientationLock.swift`): a `@MainActor` static `mask`, `.portrait` by default on iPhone and `.all` on iPad. It has `allowLandscape()` and `restorePortrait()`. Each one sets `mask`, calls `setNeedsUpdateOfSupportedInterfaceOrientations()` on the key window's root view controller, then `requestGeometryUpdate(.iOS(interfaceOrientations:))`. The chart opens in `.landscape`, so either sideways direction works and it follows how the phone is held.
- `FractalGoalsApp` gets `@UIApplicationDelegateAdaptor(AppDelegate.self)`. Its `application(_:supportedInterfaceOrientationsFor:)` returns `OrientationLock.mask`, so UIKit itself keeps every non-chart iPhone screen portrait.
- Info.plist / project.yml keep landscape listed for iPhone (required so the delegate can allow it) and drop `PortraitUpsideDown` from iPhone.
- `landscapeChart()` is folded into the new frame below and deleted.

### 2. One native `ExpandedChartFrame` (mirrors web `analytics/ExpandedChartFrame`)
New `FractalUI/Analytics/ExpandedChartFrame.swift`, presented with `.fullScreenCover`, so the app header and dock are hidden by construction:
- `GridPaper` edge to edge, with a one-cell inset (web: `padding: var(--grid-unit)`). Header row: title and title detail, `actions` (Set goal, Open in Analytics), and the close button, using the existing `FGIcon(WebIcons.close)` close style from SessionDetailView. The chart region fills the rest.
- It allows landscape when it appears and restores portrait when it disappears, using `OrientationLock`.
- It publishes a `GridSnap` environment value (cell size from `GridPaper.phone`/`.wide`, and the grid's origin in global coordinates) to the chart inside.
- Catalogue: map `analytics/ExpandedChartFrame` → this file in `apple/components.catalog.json`, and remove the custom frames.

All three callers move to it:
- `SessionDetailView` expanded chart: replace its hand-built `ZStack` with the frame.
- `ProgressChartCard`'s own `expanded` modal (side pane): present the frame instead of the 240pt `WebModal`.
- `ExpandedGoalChartSheet`: the frame with the chart filling it. "Set Goal from Chart" becomes a header action (as web's `SetGoalButton`) that opens the existing goal form as a card over the chart.

### 3. Native grid snapping (port of `pageGridSnap`)
- Pure maths in FractalFeatures (`Analytics/GridSnap.swift`): `gridShift(position:cell:)` and `snappedLength(available:cell:segments:unit:)`, ported one-to-one from [pageGridSnap.js](client/src/components/analytics/pageGridSnap.js), plus `niceTicks(domain:maxCount:)`. Unit tests use the same cases as the JS.
- New `.gridSnappedPlot()` view modifier, applied by the expanded charts (`ProgressChartCard` with `onGrid`, `ConditionChart`, `SavedViewChartView`):
  - It reads the plot frame through `chartOverlay { proxy in … proxy.plotFrame }` in global coordinates. It shifts the chart by `gridShift` on the leading and top edges, then sizes the plot with `chartPlotStyle { $0.frame(width:height:) }` to `snappedLength`. Axis widths don't depend on that padding, so one pass settles it (cap at 2 passes, like web's `MAX_PASSES`).
  - The y axis uses explicit `niceTicks` values with the domain set exactly to the first and last tick, and the plot height snapped to `segments × cell`, so every y tick lands on a grid line. The x axis does the same for trend/category charts (a session index per cell block); scatter x ticks snap the same way as y.
  - Hairline axes stay as they are (`onGrid`), with internal gridlines hidden. The background grid is the gridline.

### 4. Web fixes (no orientation lock)
- `ExpandedChartFrame.module.css` / `.jsx`: the full-screen mobile layout uses `(max-width: 768px), (max-height: 500px) and (pointer: coarse)`, so a phone in landscape gets the fixed, header-free, page-grid layout too. Portrait keeps the existing 90° rotation, and the `isMobileViewport` media query matches.
- Remove the `screen.orientation.lock('landscape')` call; it is a no-op on iOS Safari and you chose not to lock web.
- Confirm `pageGridSnap` snaps in both the rotated portrait and the native landscape case. Add a test if the landscape (unrotated, fixed overlay) path is untested.

### 5. Parity, tests and docs
- Surface recipe `session.progress-expanded` in `tests/fixtures/surface_recipes.json` (open Progress, tap the chart's expand). If the recipe runner can't capture landscape, document a deviation in `apple/parity-deviations.json`.
- Swift tests for `GridSnap` maths and `OrientationLock` mask transitions. Vitest for the web media-query helper.
- Run `check-components`, `check-native-literals`, `check-native-reuse` and lower the budgets. Update `index.md` (native orientation rule, ExpandedChartFrame).
- After approval, save this plan to `planning/landscape-expanded-charts-2026-12-14.md`.

## Critical files
- `apple/App/Sources/FractalGoalsApp.swift`, `apple/App/project.yml`, `apple/App/Sources/Info.plist`
- `apple/FractalKit/Sources/FractalUI/Primitives/FGModal.swift` (remove `landscapeChart`)
- new `FractalUI/Primitives/OrientationLock.swift`, `FractalUI/Analytics/ExpandedChartFrame.swift`, `FractalFeatures/Analytics/GridSnap.swift`
- `FractalUI/SessionDetail/SessionDetailView.swift`, `SessionSidePane.swift` (`ProgressChartCard`), `FractalUI/Goals/GoalChartsCarousel.swift`
- `client/src/components/analytics/ExpandedChartFrame.jsx` + `.module.css`
- reuse: `GridPaper` (cell sizes), `pageGridSnap.js` (algorithm), `FGIcon(WebIcons.close)`, `WebModal` (goal form card)

## Verification
1. Build and install on Fractal Review (`apple/scripts/sim-install.sh`). Expand a chart from Session Detail, the side pane and a goal. Each should rotate to landscape, hide the header and dock, and rotate back to portrait on close. Rotate the simulator on Sessions, Goals and Programs and confirm they stay portrait.
2. Take a screenshot in landscape (`sim-install.sh --shot`) and check that the y axis, x axis and every y tick sit on grid lines (pixel-check the axis x against multiples of 16 from the screen origin).
3. Web: Playwright at 402×874 (rotated) and 874×402 (landscape), with the header hidden and axes on `--grid-unit` lines. `npm test` for ExpandedChartFrame/pageGridSnap. Rebuild the client before any e2e run.
4. `swift test` (GridSnap, OrientationLock) and the three native checks.
