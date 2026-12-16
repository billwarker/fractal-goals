# Shared activity charts: Analytics, Goal Detail and Session Progress


## What the code shows
| Surface | Web | iPhone |
|---|---|---|
| Analytics screen (activity charts) | `analytics/ScatterPlot`, `MetricTrendsChart`, `GoalMarkerLayer` | `SavedViewChartView` → `ScatterChart` / `TrendLinesChart` + `goalMarks` ✅ |
| Goal Detail charts | the same components (`GoalChartView` → `SavedViewChart` / `ConditionProgressChart`) | the same `SavedViewChartView` and `ConditionChart` ✅ |
| **Session progress chart** | `sessionDetail/ProgressChartView` renders **the same** `ScatterPlot`, `MetricTrendsChart` and `ConditionProgressChart` | **`ProgressChartCard`** (`SessionDetail/SessionSidePane.swift` ~L667–1000) draws its own trend, scatter and goal-line charts. Its goal thresholds come from walking the goal tree (`goalThresholds`), as horizontal rules, not from `GoalMarkers` ❌ |

Grade for chart sharing: **B−**. Two of three surfaces share; the session chart duplicates about 300 lines
and marks goals differently from everywhere else.

## Plan
1. **Move the shared charts into `FractalUI/Analytics/`.** Move `ScatterChart`, `TrendLinesChart`,
   `ConditionChart` and `AxisTitles` out of `Goals/GoalChartsCarousel.swift` (where they're `private`)
   into `Analytics/ActivityCharts.swift`, mirroring the web's `analytics/ScatterPlot` and
   `visualizations/activities/MetricTrends`. Add `/// @web` markers, and update `components.catalog.json`
   (`native` paths, `imports`).
2. **Give them what the session chart needs:** an optional `current` instance id (the current session's
   point drawn larger, as `SidePaneWeb.scatterCurrentSide` does today), and a `selection` binding so the
   card's hover sync with the session's activity cards keeps working. Defaults keep Analytics and Goal
   Detail unchanged.
3. **`ProgressChartCard` renders through them.** Keep its own chrome: the Auto/Trend/Scatter switch,
   the goal lines toggle, the settings, the expand. Pick `ScatterChart`, `TrendLinesChart` or
   `ConditionChart` by kind, as `ProgressChartView.jsx` does. Delete its private chart bodies,
   `scatterDomain`, `yDomain` and `trendTickIndices` where the shared views cover them.
4. **Goals marked the same way everywhere:** replace `goalThresholds` (the tree walk) with
   `GoalMarkers.chartMarkers` over a `goals/conditions?activity_id=` read (the `makeGoalConditions` pattern
   in `GoalDetailModel`, via `SessionDetailModel`), so session charts show level icons at thresholds as
   the web's `GoalMarkerLayer` does. "Show goal lines" toggles the markers.
5. **Checks:** `check-components`, `check-native-reuse --update` (the reuse count should rise),
   `swift test`, and parity recipes `session.progress`, `session.progress-expanded`, `goals.detail.charts`
   and `analytics.*` via `surface-peek` before and after, compared side by side with mobile web. Re-record
   the improved surfaces.

Critical files: `Goals/GoalChartsCarousel.swift`, `SessionDetail/SessionSidePane.swift`
(`ProgressChartCard`), new `Analytics/ActivityCharts.swift`, `Analytics/ChartGoalMarkers.swift` (reused
as is), `SessionDetail/SessionDetailModel*`, `apple/components.catalog.json`.

---
