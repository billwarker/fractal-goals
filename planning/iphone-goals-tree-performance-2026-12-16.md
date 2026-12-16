# iPhone Goals tree: parity fixes and smooth pan/zoom on 2,000-goal fractals

## Status (2026-12-16, in progress)

Measured on the 2,000-goal fractal (simulator, Release, `PERF_ONLY=testGoalsTreeGesturesOnALargeFractal apple/scripts/perf-run.sh --baseline`):

| Measure | Baseline | After round 1 | After round 2 |
|---|---|---|---|
| page:goals-large (open) | 6,603 ms | 3,612 ms | 1,465 ms (before the date-formatter fix) |
| gesture:hierarchy-p95 | 271 ms | 33 ms | (run pending) |
| gesture:tree-p95 | 819 ms | 53 ms | (run pending) |
| gesture:hitch-pct | 100% | 14.8% | (run pending) |
| animated icons mounted | 200 | 20 | (run pending) |

Done: the measuring harness (seed, FrameMonitor, gesture test, report, scaling test); camera split from equatable node layers;
cached node text (NodeDisplay); culling by GoalsViewport's tiled window, clamped to the layout's extent; the hierarchy
fitted from CoreText-measured text (HierarchyDrawnBounds, checked against SwiftUI's layout) instead of drawing every
node; the tree layout's icons-only canvas below 0.2 zoom; whole-node accessibility frames; a switchable halo glow.
Found and fixed on the way: TreeLayout's compaction recursed as deep as the widest layer and crashed between 1,000 and
3,000 goals (now iterative, layout fixtures unchanged); GoalReview.day made a DateFormatter per call, twice per goal
(about 400 ms on 2,000 goals; now a day count by arithmetic and a shared formatter).

Still to do: read the round-three run and tune; the page.goals parity recipe (the fit is now computed, not measured);
the halo-vs-blur run and decision; whether a ~14 ms rebuild moves off the main thread (decide on device numbers);
the dash-direction screenshots; the device Instruments pass; write the budgets.

## Context

The review after commit `3b37d4c4` found the iPhone goal tree correct and close to the web, but with two parity gaps and no evidence about speed:

- **Parity:** the hierarchy fits about 4% smaller than the web (0.474 vs 0.495 zoom). Rows drift down the screen and one extra node fits. Each node's accessible frame also covers only its text, not the whole node. The dash direction I flipped hasn't been watched on a device.
- **Speed:** nothing measures pan/zoom smoothness. The budgets only cover page load and tab switching, on a 300-goal seed.

The goal: the tree matches the web part for part, and pan/zoom stays smooth on a **2,000-goal fractal**. That's guarded by budgets in the existing perf harness and checked once on a real iPhone.

## Grade of the current state

| Area | Grade | Why |
|---|---|---|
| Layout and edge fidelity | A | dagre port checked against web fixtures; edges cached, layered, pixel-snapped and tested |
| Parity of the hierarchy view | B | fit zoom off by 4%, node tap/accessibility frames cover only the text |
| Speed on large fractals | C+ | **Every pan/zoom frame re-runs every node's body**: the camera `@State` lives in the view that builds the nodes, and the closures stop SwiftUI skipping them. Each body calls `model.meta(node)` twice (computing `today`, formatting dates). Every animated SMART icon runs its own `TimelineView(.animation)`, even off screen. Edge glows are blur filters redrawn each frame. Layout and edges run on the main actor. None of it is measured. |
| Guarding against regressions | C | no frame-time budget, no scaling test, perf seed only 300 goals |

**Overall: B−.** The plan below aims for S+: cost tied to what's on screen, not tree size; every claim measured; budgets that only tighten.

## What we found (confirmed)

- **Fit:** the web fits to the *drawn* extents (icon SVGs, edge paths, text ranges: `flowTreeViewport.js` `getDrawnBounds` / `fitViewportToDrawn`). Its insets are `{top: overlay + 12, right: 16, bottom: 24, left: 16}`. The iPhone's `HierarchyCanvas.fit` unions whole node frames, which are a fixed 270pt wide, and uses bottom `max(36, safe area + 16)`. Both make the zoom smaller.
- **Frames:** the web node in the Goals page recipe is 270 × 64 (the React Flow node). On iPhone, `.accessibilityElement(children: .combine)` takes its frame from the text children, about 229 × 32.
- **Web rendering:** the web renders every node (no culling). Culling on iPhone is invisible in pixels, so parity isn't affected.

## Plan

### 0. Save the plan, take a baseline
- Copy this plan to `planning/iphone-goals-tree-performance-2026-12-16.md`.
- Seed the bigger fractal (step 1). Then run `apple/scripts/perf-run.sh --baseline` and one Instruments pass on the device, before any optimisation, so every later change has a number to beat.

### 1. Measure (fits the existing harness)
- **Seed:** add a 2,000-goal fractal to `scripts/browser_large_seed.py` (`large-tree-*`).
  - 1 root, then about 8 / 64 / 400 / 1,527 goals per rank.
  - Realistic name lengths and deadlines, about 30% completed, about 20% SMART.
  - Recent sessions on about 5% of leaves, so active branches glow and the dashes run.
  - It's a second root, so the existing 300-goal measures stay comparable.
- **Frame monitor:** add `FrameMonitor` (new, `FractalUI/Goals/`, alongside `Perf`).
  - It's a `CADisplayLink` that is active only while `FRACTAL_PERF_LOG` is set and a gesture is in progress.
  - `panZoom` starts and stops it, labelled by mode and gesture.
  - It writes a Perf line per gesture: `{"name":"frames","detail":"goals.hierarchy.pinch","ms":<p95 frame ms>,"note":"hitches=N frames=M"}`. A hitch is a frame longer than 1.5× the display period.
- **UI test:** add a `goals-gestures` phase to `apple/App/UITests/PerformanceTests.swift`.
  - It runs on the 2,000-goal root, in both modes and dark theme (the worst case).
  - Each mode gets 5 swipes plus 5 pinches in and out (`XCUIElement.swipe…`, `pinch(withScale:velocity:)`).
  - The view is left idle for 5s, counting redraws while nothing moves.
- **Report:** extend `apple/scripts/perf-report.mjs` with new measures:
  - `gesture:hierarchy-p95`, `gesture:tree-p95`, `gesture:hitch-ratio`
  - `page:goals-large` (opening the 2,000-goal tree)
  - `idle:goals-redraws`
  - Budgets go into `apple/performance-budget.json` from the post-optimisation run. Per the file's rule, they only tighten.
- **Scaling test:** a FractalKit test (`GoalTreeScalingTests`) generates trees of 300 and 3,000 goals and times the pipeline (tree build, active lineage, `TreeLayout.positions`, `GoalTree.edges`).
  - It asserts `t(3000) / t(300) < 15`. Linear growth is about 10 and quadratic about 100, so this catches O(n²) regressions without machine-dependent thresholds. It runs in CI's `fractalkit` job.

### 2. Make each frame's cost depend on what's on screen
1. **Separate the camera from the nodes.** Split `HierarchyCanvas` and `TreeCanvas` into two parts:
   - A camera surface that owns `camera` and the gesture, and applies `scaleEffect`/`offset`.
   - An `Equatable` nodes layer, compared on `GoalsModel.revision` plus scheme, animated icons and the visible tiles (see 3).
   - Node actions go through one stable reference (`GoalsActions`) instead of per-node closures, so `.equatable()` can skip unchanged nodes.
   - `GoalsModel` gets a `revision` counter, bumped in `rebuild()` and `refreshLevels()`.
2. **Precompute each node's text.** Add `GoalsModel.nodeDisplays: [String: NodeDisplay]`: completed label, age, due date, add-child label and spoken label. It's built once per revision, computes `today` once, and is rebuilt when the day changes. `HierarchyNode` and `FlowTreeNode` read from it instead of calling `meta(node)` twice per body.
3. **Render only nearby nodes.**
   - Nodes are drawn only if their layout rect meets the visible area, inflated by one screen.
   - Rects come from the layout: hierarchy uses `HierarchyLayout.position` plus node width and row height; tree uses `treePositions` plus `Dimensions`.
   - The visible area is snapped to tiles half a screen in size, so the nodes layer only changes when a tile boundary is crossed. Most frames don't touch nodes at all.
   - **Fitting still measures what's drawn:** after each revision change, all nodes render for the measuring pass, the view fits, and only then does culling start. That makes one heavy frame when the tree opens, which `page:goals-large` budgets.
   - Off-screen animated SMART icons stop with their nodes, so the number of running animations follows what's on screen.
4. **Glow: decide on the device.** Profile pan and pinch on the 2,000-goal tree in dark mode, with today's blur glow and with a halo glow.
   - The halo is 3 stacked semi-transparent strokes per web drop-shadow, built from the same `GoalEdges.Glow` values in `GoalEdgesCanvas.Renderer`.
   - **Decision rule:** ship the halo if the blur's gesture p95 is more than 10% worse and the halo keeps the `page.goals` dark pixel score within `surface-diff`'s slack. Otherwise keep the blur.
5. **Move the pipeline off the main thread only if needed.** If the scaling test shows tree build, layout and edges together exceeding 8ms on the 2,000-goal tree (half a 60fps frame), `rebuild()` computes them on a cancellable background task and publishes on the main actor. The existing scope fade covers the frame of delay. If it stays under 8ms, leave it synchronous.

### 3. Parity fixes
- **Fit to the drawn extents:** `HierarchyCanvas` collects icon frames and text frames (the name and meta lines), not whole node frames. The union of those plus `GoalEdges.bounds` is what the web's `getDrawnBounds` measures. Insets match the web's `{top: GoalsOptionsBar.bottom + 12, right: 16, bottom: 24, left: 16}`. If the recipe shows the web box ending at the home indicator rather than the screen bottom, keep the agent's `.ignoresSafeArea(edges: .bottom)` only as far as it matches.
- **Node frames:** in `HierarchyNode` and `FlowTreeNode`, replace `.accessibilityElement(children: .combine)` with `.contentShape(Rectangle())` plus `.accessibilityElement(children: .ignore)`, keeping the existing label, action and hint. The whole node becomes the element, as on the web.
- **Dash direction:** in the verification pass, take two simulator screenshots 0.3s apart in tree mode, and two web screenshots, and compare which way the dashes moved. Fix the sign in `GoalEdgesCanvas` if they disagree.

### Critical files
- `apple/FractalKit/Sources/FractalUI/Goals/GoalsView.swift` (`HierarchyCanvas`, `HierarchyNode`, fit)
- `apple/FractalKit/Sources/FractalUI/Goals/GoalsTreeView.swift` (`TreeCanvas`, `FlowTreeNode`, `panZoom`)
- `apple/FractalKit/Sources/FractalUI/Goals/GoalEdgesCanvas.swift` (halo glow, if chosen)
- `apple/FractalKit/Sources/FractalFeatures/Goals/GoalsModel.swift` (`revision`, `nodeDisplays`, optional background rebuild)
- New: `FractalUI/Goals/FrameMonitor.swift`, `Tests/FractalFeaturesTests/GoalTreeScalingTests.swift`
- `apple/App/UITests/PerformanceTests.swift`, `apple/scripts/perf-report.mjs`, `apple/performance-budget.json`
- `scripts/browser_large_seed.py`

Reused as they are: `Perf` (signposts and JSON lines), `perf-run.sh`, `surface-diff.mjs` and the `page.goals` recipe, `GoalEdges`, `HierarchyLayout`, `TreeLayout`.

## Verification
1. **Unit tests:** FractalKit tests pass (the scaling test, `nodeDisplays`, culling-rect maths), and the web suite passes.
2. **Parity:** run the `page.goals` and `goals.view-settings` recipes on the web and on "Fractal Perf iPhone 17 Pro". Every node part sits within 4pt, with no extra nodes, in light and dark. Pixel scores don't drop.
3. **Perf, simulator:** run `perf-run.sh` and compare with the step-0 baseline.
   - Gesture p95 and hitch ratio improve.
   - `idle:goals-redraws` is near zero when no SMART icon is visible.
   - The existing 300-goal budgets still pass.
   - Then write the new budgets.
4. **Perf, device (your iPhone):** with Instruments (Points of Interest plus Hitches), pan and pinch the 2,000-goal tree in both modes, dark theme. Record the numbers in the planning doc and use them for the glow decision.
5. **Checks:** `check-components`, `check-native-literals`, `check-web-styles` and lint pass. Commit by path.
