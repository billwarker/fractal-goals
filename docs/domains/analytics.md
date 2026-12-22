# Analytics

Charts, saved views, goal charts and history reads. Product usage analytics is in [admin](admin.md).

Primary code: `services/note_service.py`, `services/analytics_*`, `blueprints/notes_api.py`,
`blueprints/analytics_api.py`, and `client/src/components/analytics/`.

## Reads and history

`goal_analytics_queries.py` owns relational analytics attribution; `GoalAnalyticsService`
returns SQL aggregates by default and explicit chart buckets on demand (366 points for one
goal, 120 per goal for multi-goal charts). Date/activity filters apply before aggregation.
`SessionAnalyticsService` caps each evidence page at 500 instances within a paginated
session window and reports continuation for both instances and older sessions. Analytics charts
automatically traverse both continuations, merge session identities, and show loading/retry status
until full history is available. Activity/session charts wait for complete history before rendering;
Progress deep links start that history read alongside the activity catalog. Circuit section identities
are bulk-loaded, and predecessor lookups drive from indexed activity instances before session scope.
`SessionListReadModel` remains available through the opt-in `view=summary` API. The Sessions
page requests full session records so activities and notes render inline as each page loads,
without a separate detail-expansion control. `WindowedSessionRow` retains real cards in the DOM and uses CSS `content-visibility: auto`
to defer offscreen layout and paint. Intrinsic block sizes remember rendered heights; selected
and focused cards stay rendered. No observer-driven unmounting or placeholder buttons participate
in scrolling. Background
session refreshes retain the loaded list instead of replacing it with a loading screen.

## Goal charts

**Goal charts** replace the old target manager's per-goal view: saved activity, goal and session
views (`analytics_dashboards`, `kind='view'`) attach to goals through `goal_analytics_views` (migration
`d7e8f9a0b1c2`; `services/goal_chart_service.py`, `blueprints/goal_charts_api.py`; at most 12 a
goal; query views stay in Analytics). Goals point to the view, so edits flow through; deleting
a view removes its links after a warning that names its goals. Activity-threshold goals also get
a derived (never stored) "Progress toward…" chart. `useVisualizationContext` is the one chart
context for `ProfileWindow`, `AnalyticsWidget` and `SavedViewChart`; small containers render the
simplified `compact` density (`applyChartDensity`, `useContainerDensity`). Embedded charts read
bounded data (`/activities/<id>/analytics-evidence`, 500 newest). UI lives in
`client/src/components/goalCharts/`. Expanded goal charts and Session Detail's expanded Progress chart
share `analytics/ExpandedChartFrame` and `ChartGoalSurface`. See [Goal charts plan](../../planning/goal-analytics-charts.md).
On phones (`PHONE_QUERY`: `(max-width: 768px)`, or a short touch screen held sideways) the frame covers
the screen on its own page grid with the header hidden, rotated 90° when the phone is upright, and
`pageGridSnap` puts the plot's edges on grid lines. The iPhone app mirrors it in
`FractalUI/Analytics/ExpandedChartFrame.swift`, presented full screen (`expandedChart`) by Session
Detail, the Progress pane and goal charts. It is the only iPhone screen allowed in landscape:
`OrientationLock` (answered by the app delegate) keeps every other screen portrait, and iPad turns
freely. Charts inside it snap with `gridChart`/`gridSnapped` (`FractalFeatures/Analytics/GridSnap.swift`,
ported from `pageGridSnap.js` with the same test cases). The `session.progress-expanded` recipe
captures it; its frame differs from the web's by design (the web rotates inside an upright viewport,
the app turns the screen). See [Landscape expanded charts](../../planning/landscape-expanded-charts-2026-12-14.md).

Goals are marked on analytics charts on the iPhone as on the web. `FractalFeatures/Goals/GoalMarkers.swift`
ports `utils/goalConditionLines.js`. Both are checked against `tests/fixtures/goal_marker_cases.json`, and
both read `GET /{root}/goals/conditions?activity_id=`. `FractalUI/Analytics/ChartGoalMarkers.swift` draws each
goal as its level's icon, and holds the shared `ExpandableChartFrame` and `CompactChartFrame` and the
compact axes (`chartDensityOptions`). The goal timeline's summary adds the time spent on activities
(`total_duration_seconds`). The goal modal's footer hides while the keyboard is up, on both platforms,
except for the Notes composer.

## Saved views, filters and scope

Saved Analytics lists goal links and chart identity in a batched read (`DashboardService.list_dashboards`).
Views and dashboards can be pinned, renamed, duplicated and ordered by last opening; opening and
pinning preserve the content edit timestamp (migration `e3a5c7b9d1f2`). The saved browser renders one
compact view preview at a time through `SavedViewChart`. `AddViewToGoalsModal` shows per-goal chart
capacity and preserves failed drafts; the server remains authoritative for the 12-chart limit.
Registry chart implementations and the SQL console load on demand within the existing bundle budget.
Goal URLs are built by `utils/goalDeepLink.js`; `useGoalDeepLink` consumes them on the Goals page.
The filter sidebar (`AnalyticsFiltersSidebar`) composes one shared `AnalyticsScopePane` editor:
multiple charts keep optional global filters at the top, initially collapsed and using the same
section styling and editor/tray collapse behavior as chart filters, above
keyboard-accessible chart tabs with independent Filters and Group by sections. Chart scope lives in
`windowState.localFilters` and round-trips with saved layouts. The shared editor orders Filters
(Time range first when chosen in single-chart views), Chart controls, then Group by. All filters,
including Time range, start hidden unless active and are chosen from a bottom tray beneath
the filter editors, with shared section padding and no separate heading. Collapsing Filters hides
both the editors and the tray while preserving their selections. `AnalyticsFilterHeader` places a
selection info icon beside each type heading (portalled tooltip on hover/focus/tap) and a Clear
button on the right; there is no separate chip row or inline selection-name preview. The tray is
`AnalyticsFilterTray`. Time range remains a global
choice in dashboards. `analyticsChartScope.resolveAnalyticsChartScope` intersects chart scope
with global scope in the shared visualization context, including both tag/session match clauses.
If a dashboard is reduced to one locally filtered chart, both scopes remain editable. The sidebar
loads on demand and its old file-size exception has been removed.
See [Analytics experience overhaul](../../planning/analytics-experience-overhaul.md) for phased delivery
and the remaining annotation work.
