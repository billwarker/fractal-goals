# Goal Detail modal: iPhone ↔ mobile web parity pass

## Context

You compared the Goal Detail modal on the Fractal Review simulator with mobile web, screen by screen
(Details, Timeline, Activities, Notes, Sequence), and listed what each platform should take from the
other. The aim is the same modal on both: iPhone adopts the web's charts, sequence screen, notes rail
and panning title; mobile web adopts the iPhone's review call-to-action and Analytics header; both get
tighter activity groups, a time-spent summary and a footer that steps aside for the keyboard.

What the code shows today:
- **Charts:** the iPhone's compact saved-view chart (`ScatterChart` in
  `FractalUI/Goals/GoalChartsCarousel.swift`) draws no x ticks, puts y ticks on the right, has no caption
  and no goal markers. The web marks goals at their thresholds with `utils/goalConditionLines.js`
  (`goalMarkers`, `goalChartMarkers`) and `analytics/GoalMarkerLayer.jsx`, fed by
  `GET /{root}/goals/conditions?activity_id=…` (`fractalApi.getActivityGoalConditions`). The iPhone has no
  port of either, so neither compact nor expanded charts show goals.
- **Timeline:** `GoalTimelineView.swift` has no gap between "No work recorded yet" and the heatmap's year
  row. Neither platform shows time spent, although `services/goal_activity_heatmap.py` already returns
  `total_duration_seconds`.
- **Activities:** the linked-group control is a full-size switch plus a label on both platforms. Nested
  groups add a leading pad at each level (`GoalActivitiesView.swift`; `ActivityAssociator` on web).
- **Notes:** the iPhone's activity and session icons sit on the bracket line
  (`Notes/NotesView.swift`, the `Rail` geometry). The goal title truncates with "…" rather than panning,
  even though `FGPanningText` (`Primitives/FGChrome.swift`, a port of `atoms/PanningText`) exists.
- **Sequence:** `GoalSequenceScreen` (`Goals/GoalDetailScreens.swift`) is plain cards. The web's
  `GoalSequenceSubView.jsx` has a numbered step row (drag handle, level icon, status, ↑ ↓ ×), compact
  "+ Add" rows with level icons, and the out-of-scope note.
- **Keyboard:** the goal modal's footer rides up on the keyboard. `KeyboardAssist.visible` (iPhone) and
  `useSoftKeyboardVisible` (web) already exist from the Session Detail work.

## Grade of the current state: **C**

| Area | Grade | Why |
|---|---|---|
| Charts on goals | D | iPhone compact chart unlike the web; goals not marked anywhere on iPhone |
| Timeline | C+ | Cramped empty state on iPhone; time spent missing on all platforms |
| Activities | C | Bulky toggle; nesting squeezes content on both platforms |
| Notes and header | C | Icons cross the rail; long titles truncate instead of panning |
| Sequence | D | iPhone layout differs from the web throughout |
| Keyboard | C | Footer covers the field being edited |
| Parity tooling | B | Recipes exist for goal detail, but not for every tab or for the sequence screen |

## Plan for an S+ result

### 1. Goals on charts (shared logic, then both chart sizes)
- Port `goalMarkers` / `goalChartMarkers` / `isMarkedThreshold` to `FractalFeatures/Goals/GoalMarkers.swift`
  as pure functions. Drive both the JS and Swift tests from one fixture, `tests/fixtures/goal_marker_cases.json`
  (the repo's shared-fixture pattern), so the two can't drift.
- Add `GoalDetailModel.makeGoalConditions(activityId:)`: a `CachedRead` of `goals/conditions?activity_id=`.
- New `ChartGoalMarks` (`@ChartContentBuilder`) draws each marker as the web does: the goal's level icon
  (`GoalIcon`, colour from `levels.color`) at the threshold point, or on the axis for a one-rule goal.
  The chart's own goal comes first and is emphasised. Use it in `ScatterChart`, `TrendLinesChart` and
  `ConditionChart`, compact and expanded, keeping each threshold inside the axis domain
  (`goalLineAnnotations`' role).
- Restyle the compact `ScatterChart` / `TrendLinesChart` to the web's compact density: y ticks on the left,
  x ticks under the plot, hairline frame, an expand glyph in the top-right corner, and the caption
  "Reps vs Distance from Wall · N sessions" below. Reuse `gridChart`, `axisValueText` and `TrendXAxis`.

### 2. Details screen
- **Web:** `GoalReviewBanner.jsx` takes the iPhone's layout (title and text on the left, Review button on
  the right, same row). Under a narrow-container query it stacks, keeping desktop safe.
- **Web:** the Analytics header becomes one row, as on iPhone: "Analytics", ‹ dot pager ›, then
  "+ Add chart" right-aligned. Replace "1 of 2" with the dot pager, with `aria-label="Chart 1 of 2"`
  kept for accessibility and e2e. Update `goal-charts.spec.js`'s "1 of 2" assertions to the label.

### 3. Timeline screen
- **iPhone:** one grid unit between the empty-state line and the year row (`GoalTimelineView.swift` ~L38).
- **All platforms:** "N days with recorded work · N completed activities · 3h 20m on activities"
  from `total_duration_seconds`, formatted as the web formats durations elsewhere; the clause is left out
  when the total is 0. Change `GoalActivityHeatmap.jsx` (desktop and mobile web) and its Swift counterpart.
  Add a unit test on each side.

### 4. Activities screen (both platforms)
- **Compact linked-group control:** a small switch (scaled to the web's `atoms/Toggle` sm size), with the
  "Linked/Unlinked" label beside it at xs size, on one line.
- **Nested groups keep the outer width:** drop the per-level leading padding and border insets. Show depth
  with a left rule and the group header's indent only, as done for Session Detail's nested sections.
  Apply to `GoalActivitiesView.swift` and `ActivityAssociator.jsx` (+ its CSS).

### 5. Notes rail and header
- **iPhone:** break the bracket and rail lines around each activity or session icon, as `Rail.Line(gaps:)`
  already does for day nodes. Size the gap from the icon's frame, matching `NoteTimeline.module.css`.
- **iPhone:** the goal title in the modal header uses `FGPanningText` (pans when it overflows, still when
  Reduce Motion is on), as the web does.

### 6. Goal sequencing (iPhone matches the web)
- Rebuild `GoalSequenceScreen` from `GoalSequenceSubView.jsx` + `GoalDetailModal.module.css`
  (`sequenceSteps`, `sequenceStep`, `sequenceAddCard`, `sequenceScopeNote`):
  - **Steps:** each step is a bordered row with a ⋮⋮ handle, a numbered circle, the level icon, the
    truncated name, its status, and ↑ ↓ × icon buttons. Drag reorder uses the existing reorder primitive
    if one is in the catalogue; otherwise ↑/↓ only.
  - **Add rows:** compact dashed-border rows with the level icon, truncated name and a right-aligned
    "+ Add" (or "+ Add (done)").
  - **Scope note:** "N siblings are outside {program}…" when the page is scoped to a program.
- Add catalogue entries and a `goals.detail.sequence` surface recipe.

### 7. Keyboard: the footer steps aside (both platforms)
- **iPhone:** in `GoalDetailView`, hide `footer(…)` and the sub-screen footers while `KeyboardAssist.shared.visible`.
- **Web:** in `GoalDetailModalFooter.jsx`, return null while `useSoftKeyboardVisible()` is true
  (touch screens only, as built).

### 8. Parity, tests and docs
- **Recipes:** add `goals.detail.timeline`, `goals.detail.activities`, `goals.detail.notes` and
  `goals.detail.sequence` if missing. Run `surface-peek` per tab at 402pt (and the 390pt device), then
  re-record `apple/surface-scores.json` for the improved surfaces.
- **Checks:** run `check-components`, `check-native-literals --update`, `check-native-reuse --update`,
  vitest, `swift test`, and the goal-related e2e specs (rebuild the client first).
- **Docs:** update `index.md` (goal markers on iPhone, the time-spent summary). Save this plan to
  `planning/goal-detail-parity-2026-12-15.md` once approved.

## Critical files
- iPhone: `Goals/GoalChartsCarousel.swift`, `Goals/GoalDetailView.swift`, `Goals/GoalDetailScreens.swift`,
  `Goals/GoalTimelineView.swift`, `Goals/GoalActivitiesView.swift`, `Notes/NotesView.swift`;
  new `FractalFeatures/Goals/GoalMarkers.swift`; `FractalFeatures/Goals/GoalDetailModel*`.
- Web: `goalDetail/GoalReviewBanner.jsx`, the goal charts header (`goalCharts/*`), `goalDetail/GoalActivityHeatmap.jsx`,
  `goalDetail/ActivityAssociator.jsx`, `goalDetail/GoalDetailModalFooter.jsx`, plus their CSS modules.
- Shared: `tests/fixtures/goal_marker_cases.json`, `tests/fixtures/surface_recipes.json`, `apple/components.catalog.json`.
- Reuse: `goalConditionLines.js`, `GoalMarkerLayer.jsx` (behaviour reference), `FGPanningText`,
  `KeyboardAssist`, `useSoftKeyboardVisible`, `gridChart`, `GoalIcon`, `Rail.Line(gaps:)`.

## Verification
1. `swift test` (GoalMarkers over the shared fixture, timeline summary) and vitest (the same fixture,
   heatmap summary, review banner, footer hidden with the keyboard).
2. Simulator side by side with mobile web on each tab, using your screenshots' fractals:
   - goal markers on the compact and expanded charts;
   - the Review button on the right on web, and the Analytics header on one row;
   - the time-spent line;
   - a compact toggle, with nested groups at full width;
   - icons clear of the rail, and a long title panning;
   - the sequence screen matching the web;
   - the footer gone while typing a note.
3. Recipes via `apple/scripts/surface-peek.sh` for each goal detail tab; the affected-parity run passes
   after re-recording.
4. e2e: `goal-charts.spec.js`, `goal-activity-heatmap.spec.js`, plus the other goal detail specs on
   desktop and mobile.
5. Install on the Fractal Review simulator and your iPhone (once CI on PR #28 is green, to keep commits
   separable).
