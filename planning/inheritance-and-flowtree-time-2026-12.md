# Cross-platform gate, inheritance fixes, and FlowTree time breakdown

Branch: `feat/inheritance-and-flowtree-time` (created). Save as `planning/inheritance-and-flowtree-time-2026-12.md` once approved.

## Context

Five requests, all touching "which goals does this activity time belong to":

1. **A parity gate.** Every new feature should ship on desktop web, mobile web and the native iPhone app. Today's gates check that web components are *catalogued*, not *built* on the iPhone.
2. **Circuit members missing from Session Detail's Goal Hierarchy (web).** `getCurrentSessionInstanceIds` (`client/src/utils/sessionGoalScope.js:10-28`) keeps only `type === 'activity'` section items. Circuit member instances live in `circuitRuns[].slots/rounds[].members`, so they're dropped. Selecting a member highlights nothing, and its branches draw as dashed (no evidence). A unit test (`sessionGoalScope.test.js:24-31`) asserts this wrong behaviour. The server payload is correct, and the iPhone app doesn't have this bug.
3. **Upward inheritance looks wrong in Goal Details.** The server resolver (`services/effective_goal_activities.py`) correctly rolls direct and group links up through all descendants and subgroups. What goes wrong:
   - **(a) Stale caches.** Activity-side mutations (`contexts/ActivitiesContext.jsx`, `hooks/useActivityGoalAssociations.js`) don't invalidate ancestors' `goalActivities` queries, which have a 5-minute `staleTime`. This is the most likely cause of what you saw.
   - **(b) One-off links never show in Goal Details:** neither on the goal they're linked to nor on its ancestors.
   - **(c) Six server paths match only the exact `group_id`, so subgroup activities are dropped.** The paths: `goal_evidence_query.py:25`, `goal_condition_evidence.py:96`, `goal_history_read_model.py:97,244`, `goal_timeline_service.py:336`, `metrics.py:105`, `note_service.py:359`. The timeline, heatmap, completion conditions and metrics disagree with the Goals list.
   - **(d) Copies that don't roll up.** `utils/planGoalsView.js`, `analytics/annotate/GoalParentPicker.jsx`, and the iPhone's offline `SessionDetailModel.effectiveGoalsView` (which ignores groups entirely).
   - **(e) Wrong labels, web and iPhone.** Activities inherited from a child's group say "Included via linked group".
   - **(f) Batch save creates direct links.** It sends activities that come from the goal's own groups as direct links (`useGoalAssociationMutations.js:159`, `GoalActivities.swift:115`).
4. **Sibling time ratio on the FlowTree.** Each parent→child edge gets a label with the child's share of time among its siblings. Shared instances count in full for each sibling (your choice), so the ratio is child ÷ sum of sibling totals.
5. **Edge details.** Hover (desktop) or tap (touch) an edge to see the child's total activity time and when its last timeline activity was.

Decisions you made: count shared time in full for each sibling; show labels on the edges; use the flowtree's evidence window (plus All time); show one-off links in a read-only "Logged one-off" section, both on the goal they're linked to and on its ancestors.

## Grade of the current codebase against this plan: **B−**

| Area | Grade | Why |
|---|---|---|
| Parity tooling | A− | Unusually thorough: catalogue, recipes, paint and frame diffs, ratchets. But it checks that things are *recorded*, never that they're *built*, so new web features can sit as `missing` indefinitely. `parity:behind` only reports. Hooks, utils and `FlowTree.jsx` aren't catalogued. The fixture exporters have no `--check`. Nothing ties a new API route to an iPhone call site. |
| Inheritance correctness | C | One canonical resolver with a good docstring, but six parallel SQL paths have a weaker rule, three client and Swift copies drift, no shared fixture pins the behaviour across Python, JS and Swift, and cache invalidation is scattered. |
| Session Detail hierarchy | C+ | The server is right, the iPhone is right, and one web helper plus a test that asserts the bug are wrong. |
| Time attribution | C | Three different models (evidence, timeline, analytics), none of which can answer "per-goal time for the whole tree" in one bounded call. The analytics model ignores activity↔goal links altogether. |
| FlowTree extensibility | B | Clean split between layout, graph and presentation, and the layout is pinned to fixtures shared with the iPhone. But edges are deliberately non-interactive on both platforms, and the iPhone merges hierarchy trunks so edges lose their identity. |

## S+ plan

### Phase 0 — The parity gate (lands first, so the rest of this work goes through it)

Goal: a web feature can't merge without either an iPhone build or an explicit, reviewed deferral, and it must work at both web breakpoints.

1. **Turn `parity:behind` into a gate.** Extend `apple/scripts/check-components.mjs` with `--since <base>` (Frontend CI already runs it on PRs). For each catalogue entry whose `webHash` changed in this branch and isn't `web-only`, require one of:
   - `verified.webHash` updated, meaning the iPhone was re-matched in the same PR; or
   - an entry in a new `apple/parity-pending.json` (`{component, reason, issue, addedOn}`). Pending entries older than 14 days fail the nightly `parity-nightly.yml` and appear in the PR comment.

   New catalogue entries with status `missing` now count as gaps unless declared `web-only` with a reason, so the backlog can no longer absorb them silently.
2. **Widen the catalogue** (`client/scripts/catalog-components.mjs:56-60,163`) to top-level `client/src/*.jsx` (`FlowTree.jsx`). Add a `logic` layer for `client/src/utils/**` and `components/**/*.js` modules that have a Swift port. Map each one to its Swift file and shared fixture (`flowTreeLayout.js` ↔ `TreeLayout.swift`, `sessionGoalScope.js` ↔ `SessionDetailModel.swift`, …).
3. **Add `--check` to the fixture exporters** (`export-shared-model-cases.mjs`, `export-flow-tree-layout.mjs`, `export-session-op-cases.mjs`) and run them in Frontend CI, so web logic can't change without updating the cases the iPhone is tested against.
4. **API coverage.** Add `apple/scripts/check-api-coverage.mjs`, which maps every `docs/api/openapi.json` path to a native call site (grep of `api.get/post("…")` path templates, normalised) or an allowlist entry in `apple/api-coverage.json` (`web-only` with a reason). Run it in Frontend CI and add `blueprints/**` to the `apple-ci.yml` path filter.
5. **Both web widths.** A new catalogued overlay or screen component must be referenced by a surface in `client/e2e/sweep/manifest.js` (the visual sweep runs it at phone and desktop widths). Enforced in `check-components`.
6. **Process.**
   - Add a "Cross-platform rule" to `CLAUDE.md`: every feature plan has Web desktop / Web mobile / iPhone sections, and `check-components --since origin/main` must pass.
   - Add `.github/pull_request_template.md` with the same three checkboxes.
   - Add `check-components --since origin/main` and `check-parity` to `.githooks/pre-push`.
   - Update `apple/PARITY.md` and `index.md` (quality tooling).

### Phase 1 — Circuit members in Session Detail's hierarchy

- Web: make `getCurrentSessionInstanceIds(sections, circuitRuns)` expand `{type:'circuit'}` items through the run's `slots[].activity_instance_id` and `rounds[].members[].activity_instance_id`. Pass `circuitRuns` from `useActiveSessionData()` into `useSessionGoalsViewModel`. Also have `completedEvidenceGoalIds` use the same helper so all three sets agree.
- Server tidy-up: `circuit_service._attach_member_goals` uses `associated_goals` (direct links only). Switch it to `_get_effective_activity_goals` so group-linked member goals attach too. In the goals view (`goal_tree_service.py:151`), add one-off-link ancestors to `automatic_goal_ids` via `resolve_instance_goals`.
- iPhone parity gaps found along the way: the pane label should read "GOALS: <activity>" when a goal is selected (`SessionSidePane.swift:199`), and the selected highlight should include the instance's one-off links (`edgeStates`).
- Tests:
  - Fix `sessionGoalScope.test.js`.
  - View-model cases for a selected circuit member.
  - A pytest asserting the goals view includes member definitions.
  - An e2e step in `circuit-tags.spec.js` (or a new `session-goal-hierarchy.spec.js`): select a circuit member and check its goal branch is highlighted.
  - A surface recipe checkpoint for the selected-member state on both platforms.

### Phase 2 — One inheritance rule everywhere

1. **A single SQL definition.** Add `services/goal_activity_scope_sql.py`, whose recursive CTE expands a goal set into its descendants and each linked group into its subgroups. Use it to replace the exact-`group_id` checks in the six paths listed in 3(c). The Python resolver stays the reference for in-memory work.
   - Completion conditions may change. Write `scripts/reconcile_conditions_after_subgroup_fix.py`: a dry-run report, then a reconcile run through `goal_condition_service.reconcile_goal` (announced as normal `goal_changes`).
2. **Shared fixture.** `tests/fixtures/effective_goal_activities_cases.json` (trees, groups with subgroups, links, one-off links, parent inheritance, deleted rows → expected effective activities and sources per goal). Run by:
   - pytest, against the resolver and the SQL CTE;
   - vitest, against `planGoalsView.js` and `GoalParentPicker`, rewritten on one shared `utils/effectiveGoalActivities.js`;
   - Swift, against `SessionQuery.effectiveActivities` and the offline `effectiveGoalsView`, rewritten to use it.
3. **Source-accurate payload** (additive). Each entry in `GET /goals/<id>/activities` gets `sources: [{kind: direct|own_group|descendant|descendant_group|parent|one_off|one_off_descendant, goal_id, group_id?, instance_count?, last_logged_at?}]`. `has_direct_association` becomes true only for a real link row. Regenerate OpenAPI and the Swift client.
4. **Goal Details UI (web and iPhone together).**
   - Captions come from `sources`: "Included via linked group" only for `own_group`; "↑ from <child>" or "↑ via <child>'s <group> group" for inherited ones.
   - The Linked/Unlinked switch is unchanged, but groups shown only through inheritance get an "Inherited" chip instead of a misleading switch.
   - New read-only **Logged one-off** section, listing activities that reach the goal only through one-off instance links:
     - linked to this goal itself: "one-off · 3 times, last 12 Dec";
     - linked to a descendant: "one-off · from <child>".
     - Dashed cards with no catalogue link controls, so a one-off link never becomes a reusable link. Tapping a card opens the goal's timeline filtered to that activity.
     - The data comes from the existing `instance-linked-activities` query (`activity_association_service.py:277`, already recursive over descendants), merged into the same payload.
   - `persistAssociations` and `GoalActivities.swift` send only `direct` ids, which fixes 3(f).
5. **Cache coherence.** Add one helper, `invalidateGoalActivityReadModels(queryClient, rootId)` in `hooks/queryKeys`-adjacent code, that invalidates `goalActivities`, `fractalTree` evidence, `goalTimeline` and `goalCondition` for the root. Call it from every ActivitiesContext mutation, `useActivityGoalAssociations`, the group-link mutations and the one-off link hook. Add a vitest that checks each mutation hook calls it. On the iPhone, the same invalidation runs on the matching `CachedRead` keys.

### Phase 3 — FlowTree time stats (server)

- **New read model:** `services/goal_time_stats.py` → `GET /api/<root_id>/goals/time-stats?days=<n|all>`. One bounded query pass, the same shape as `get_recent_evidence_goal_ids`:
  - completed live instances in the window;
  - `_get_effective_activity_goals` (which now handles subgroups) plus `resolve_instance_goals` for one-off links and their ancestors;
  - each instance counted **once per goal**, and in full for every goal it reaches. Since effective goals already include ancestors, a goal's total is its subtree total with no double counting inside it.
- **Instance seconds:** server-side twin of `utils/sessionTime.js` `liveInstanceSeconds` (`duration_seconds`, else `time_stop − time_start − total_paused_seconds`). Circuit members that have no own timing take the circuit run's `duration_seconds`, divided equally across that run's member instances, so a circuit's time isn't multiplied by its member count. Pinned by a new `tests/fixtures/instance_seconds_cases.json` shared with vitest and Swift.
- **Response:** `{window_days, cutoff, goals: {<id>: {seconds, instance_count, last_activity_at}}}`.
  - `last_activity_at` is all-time, independent of the window. It's the latest timeline entry time.
  - An integration test asserts it equals the newest entry from `GoalTimelineService` for every goal in a seeded fractal, so "last timeline activity" means the same thing in both places.
- Ratios are not stored. The client computes them per parent: `child.seconds / Σ siblings.seconds`. Paused and completed children stay in; deleted ones don't.
- Add it to OpenAPI and `DEMO_READ_ENDPOINTS` (the demo shows it too), and classify it for the demo snapshot test. Add a performance test asserting a constant query count independent of tree size.

### Phase 4 — FlowTree UI, built on all three platforms

**Shared presentation logic:** `client/src/components/flowTree/flowTreeTimeStats.js`, with these pure functions:
- `siblingShares(tree, stats)` → `{edgeId: {share, seconds, lastActivityAt}}`;
- `formatShare`: whole %; "<1%" for nonzero values that round to 0; "—" when every sibling has 0;
- `formatDuration` and the relative "last active" text.

It gets a fixture exporter with `--check`, and its Swift port is `FractalFeatures/Goals/GoalTimeStats.swift`.

**Web desktop**
- `useGoalTimeStats(rootId, days)` uses query key `['goalTimeStats', rootId, days]` and is invalidated with the `sessions` and evidence roots.
- `buildGraphPresentation` (`flowTreeGraphUtils.js:293`) adds `share` to the edge `data`.
- `TreeCenterEdge` (`flowTreeEdges.jsx`):
  - draws its label with `EdgeLabelRenderer` at the segment midpoint (a token-styled pill, hidden below a zoom threshold so dense trees stay readable);
  - adds a wide invisible `interactionWidth` hit path;
  - on hover or focus, shows the existing `atoms/Tooltip` in portal mode: "<child> · 2h 14m in the last 30 days · 38% of <parent>'s branch · Last activity 3 days ago".
- A new custom `HierarchyStepEdge` replaces React Flow's `step` in hierarchy mode, with its label on the child's vertical stub.
- Keyboard access: set `edgesFocusable` to true only for stat-bearing edges. Remove the conflicting `pointer-events` rules (`FlowTree.css:45,92`).
- Add a "Time split" toggle to `FlowTreeOptionsPane` (default on). It follows the existing evidence window selector, plus "All time".

**Web mobile**
- Labels show the same way.
- Tapping an edge (via the wide hit path) opens the same content as a portal dropdown anchored at the tap point, using the shared anchored-portal positioning, not a hover tooltip. Tapping elsewhere closes it.
- Add a `flowtree-edge-stats` surface to the sweep manifest and a recipe in `surface_recipes.json`.

**iPhone**
- In `GoalEdges.swift`, keep a parallel `[EdgeHit(id, childId, parentId, segment)]` list next to the merged draw layers, so trunks can stay merged for drawing.
- `GoalEdgesCanvas.swift` draws the share labels (`FGText` + a token-styled pill primitive from ComponentSpecs).
- Hit testing: a transparent overlay maps taps to the nearest `EdgeHit` within 22pt and presents `.fgDropdown` holding a new `FGEdgeStatsCard` primitive (gallery specimen, `parity:diff`).
- `GoalsModel` fetches `goals/time-stats` with the same window. `GoalsOptionsBar` gets the Time split toggle.
- Catalogue entries for `flowTreeEdges`, `FlowTreeOptionsPane` and `flowTreeTimeStats` get their native mappings. Run `check-components` and `parity-capture.sh` side by side.

### Phase 5 — Docs

- `index.md`: one inheritance rule plus its fixture; the time-stats read model; the parity gate under quality tooling.
- `planning/ui-contracts-reference.md`: flowtree edge labels and stats.
- `apple/PARITY.md` Goals checklist: add "Time split labels" and "Edge stats", checked off when the iPhone ships them.

## Critical files

- Gate: `apple/scripts/check-components.mjs`, `client/scripts/catalog-components.mjs`, new `apple/parity-pending.json`, new `apple/scripts/check-api-coverage.mjs` and `apple/api-coverage.json`, `.github/workflows/frontend-ci.yml`, `apple-ci.yml`, `.githooks/pre-push`, `CLAUDE.md`, new `.github/pull_request_template.md`.
- Circuits: `client/src/utils/sessionGoalScope.js`, `client/src/hooks/useSessionGoalsViewModel.js`, `services/circuit_service.py:226`, `services/goal_tree_service.py:151`, `apple/.../SessionDetail/SessionSidePane.swift`.
- Inheritance: `services/effective_goal_activities.py`, new `services/goal_activity_scope_sql.py`, the six exact-group paths, `services/activity_association_service.py`, `client/src/components/goalDetail/*` (`ActivityAssociator.jsx`, `ActivityMiniCard.jsx`, `ActivityGroupContainer.jsx`), `hooks/useGoalAssociationMutations.js`, `contexts/ActivitiesContext.jsx`, `utils/planGoalsView.js`, `apple/.../Goals/GoalActivities.swift`, `GoalActivitiesView.swift`, `SessionQuery.swift`, `SessionDetailModel.swift`.
- FlowTree: new `services/goal_time_stats.py`, `blueprints/goals_api.py`, `client/src/FlowTree.jsx`, `FlowTree.css`, `components/flowTree/{flowTreeEdges.jsx,flowTreeGraphUtils.js,FlowTreeOptionsPane.jsx}`, new `flowTreeTimeStats.js` and `useGoalTimeStats`, `pages/FractalGoals.jsx`, `apple/.../Goals/{GoalEdges.swift,GoalEdgesCanvas.swift,GoalsModel.swift,GoalsView.swift}`.

## Verification

- `./run-tests.sh verify` (pytest, vitest, contrast, responsive). Rebuild the client before Playwright and run it on a port other than 8012.
- New Playwright: a circuit member highlighted in the Session Detail hierarchy; Goal Details on a grandparent showing a grandchild's group activity, subgroup activity and one-off entry in "Logged one-off" (also shown on the goal the one-off link was made to), right after linking it from the activity builder (no reload); FlowTree edge labels plus the hover tooltip on desktop and the tap dropdown at 390px.
- `swift test` in `apple/FractalKit`, with the shared fixtures (effective activities, instance seconds, time stats). `FRACTAL_TEST_SERVER=… swift test` for the live suite against the new endpoint.
- `node apple/scripts/check-components.mjs --since origin/main`, `check-parity.mjs`, `check-api-coverage.mjs`, and each exporter's `--check`. `npm run parity:surfaces` for the new edge-stats surface, and `parity-capture.sh` for Goals side by side.
- Gate self-test: a throwaway commit that edits a catalogued component without iPhone work must fail `check-components --since`.
- Condition reconcile script: run it in dry-run on a prod snapshot, review the list of goals that would change with you, then run it.

## Implementation notes (2026-12-18)

All five phases are built on web desktop, web mobile and the iPhone. Each change from the plan above is listed here with its reason.

**Phase 0: the gate**
- `check-components.mjs --since <base>` runs in Frontend CI on pull requests and in the pre-push hook. A component counts as followed only when it is stamped by `client/scripts/parity-stamp.mjs` (or `parity:diff --update`), or acknowledged in `apple/parity-pending.json` for its current fingerprint. Pending entries fail the nightly run (`parity-nightly.yml`, job `parity-pending`) after 14 days.
- Ported web modules are found from the web files that Swift sources cite (e.g. `sessionTime.js` ↔ `SessionTime.swift`). This replaced the planned `logic` catalogue layer, so there is no hand-kept mapping to drift.
- The catalogue now includes top-level `client/src/*.jsx` files that a component renders (`FlowTree.jsx`).
- Components catalogued after the first build start unverified. Previously the catalogue auto-stamped anything with a native type as matched, which would have let the gate pass without a check.
- `check:fixtures` covers all three exporters. API coverage started from a baseline of 84 routes the iPhone doesn't call; that baseline can only shrink, plus 26 declared web-only.

**Phase 1: circuit members**
- Done as planned.
- The iPhone pane gained the "Goals: <activity>" label and one-off links in its highlight.

**Phase 2: inheritance**
- `has_direct_association` keeps its meaning ("on this goal itself"). A new `has_direct_link` marks link rows, and saves use it (`isDirectLink`). This avoided rewording every count and badge.
- One-off entries come back only with `?include=one_off`. The session picker and SMART's Achievable read the same list as a catalog, so including them there would have broken the rule that one-offs never become reusable.
- Groups shown only by inheritance keep their switch, and their badge reads "Inherited" instead of "Unlinked". The switch is still the way to link them.
- Not built: tapping a one-off card to open the timeline filtered to it.
- `GoalParentPicker` uses the shared rule without ancestors (`includeAncestors: false`). Its "only associated goals" filter is about where a new goal belongs, and listing every ancestor would defeat it.
- The iPhone needed no cache change: it fetches a goal's activities on every load.
- `scripts/reconcile_conditions_after_subgroup_fix.py`: dry runs on the test and local development databases found no changes. Run it in dry-run mode against production before deploying, then with `--apply`.

**Phase 3: time stats**
- No shared `instance_seconds_cases.json`: only the server computes instance seconds, and the integration tests pin the rule.
- The query count is constant in tree size (tested).

**Phase 4: FlowTree UI**
- Labels are hidden on only-children (always 100%) and on branches with no time.
- Stat edges are not `focusable`: React Flow would announce them by goal id. The label buttons are the keyboard path.
- Revised after review (2026-12-18): a coloured dot with the number in plain text replaces the pill label. Only the
  dot takes the pointer; edges take none. In the hierarchy the dot sits on the trunk junction, with the number above
  the branch. Tree numbers go on the side of the dot the line leaves clear.

**Verification**
- pytest (time stats, subgroup parity, sources, one-off listing, circuit scope), vitest (3,167 tests), Swift (shared cases for effective goals, sources wording and the time split), and Playwright `e2e/inheritance-and-time-split.spec.js` on desktop and mobile.
- iPhone side-by-side captures are still to run. Each affected component is acknowledged as `pending` in `apple/parity-pending.json` until it is stamped.
