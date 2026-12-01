# iPhone ↔ mobile-web parity: handoff for the next agent

Read this with `planning/iphone-parity-phase-2-2026-11-30.md` (the current plan: web consistency, honest
metrics, a fast loop, every screen native), `planning/iphone-component-parity-system-2026-11-30.md` (the
original plan and its progress log) and the "Components and the process for parity work" section of
`apple/PARITY.md` (the rules every change follows).

The user's rule: the iPhone app should look and behave like mobile web, measured, not judged by eye. The web
(and the Mac app, which is the web in Tauri) changes first. The iPhone follows.

Working rules:
- Commit only when the user asks.
- Plans go through plan mode with an F–S grade and an S+ plan, then get saved to `planning/`.
- Never edit applied migrations; don't deploy.
- Refer to the user as they/them.

## 1. The system as built

| Piece | Where | What it does |
|---|---|---|
| Catalogue | `apple/components.catalog.json` ← `client/scripts/catalog-components.mjs` | Every web component: layer, iPhone type (`/// @web <id>` markers), status, gallery specimens, recipes, verification stamp |
| Catalogue check | `apple/scripts/check-components.mjs` (tier 0 CI; Apple CI runs `--strict`) | Fails on uncatalogued components, broken native refs, stale specs, new gaps beyond `apple/parity-backlog.json` |
| Behind-list | `npm run parity:behind` (`client/scripts/parity-behind.mjs`) | What web changes left the iPhone stale or missing |
| Web gallery | `client/gallery.html`, `client/src/gallery/specimens.jsx` | Every primitive, overlay and first composites, in each variant; dev server only |
| Specs | `client/scripts/extract-component-specs.mjs` → `tests/fixtures/component_specs.json` → `apple/scripts/generate-component-specs.mjs` → `FractalDesign/ComponentSpecs.swift` | Each specimen measured at 390pt/3×/touch in light and dark, with part positions, rendered weights and shadows. Also `WebIcons` (the web's icon paths) |
| Native primitives | `apple/FractalKit/Sources/FractalUI/Primitives/` | `FG*` views and styles drawn only from `ComponentSpecs` (see the PARITY.md list) |
| Native gallery | `FractalUI/Gallery/ComponentGallery.swift`, `App/Sources/GalleryCapture.swift`, `apple/scripts/gallery-capture.sh` | Same specimen ids, rendered by a Debug build launched with `--gallery` |
| Component diff | `client/scripts/component-diff.mjs`; scores in `apple/component-scores.json` (ratchet) | Size within 1pt and ≥0.93 pixels the same; `--update` stamps components `matched` |
| Report | `npm run parity:report` → `apple/.build/gallery/report.html`, published as a private page (https://claude.ai/artifact/3oDDVrFAo6vdphQ9hR3PVM) | Side-by-side strips |
| Surface recipes | `tests/fixtures/surface_recipes.json`; `client/scripts/surface-recipes.mjs` (web), `apple/App/UITests/SurfaceRecipeTests.swift` + `apple/scripts/surface-capture.sh` (app), `client/scripts/surface-diff.mjs` | Opens overlays by role and accessible name on both platforms and compares panel frames (within 2pt) |
| Overlay shells | `.fgModal` (FGModal.swift), `.fgDropdown` (FGDropdown.swift), `BottomSheet`/`FGSheetPanel` | The web's Modal (card/sheet/fullscreen), anchored dropdowns, bottom sheets |
| Literal ratchet | `apple/scripts/check-native-literals.mjs`, `apple/literal-budget.json` (tier 0 CI) | Per-file count of hand-set sizes and colours; may only fall |
| Session reuse | `client/scripts/lib/showcaseSession.mjs`; `FileCredentialStore`; `App/UITests/UITestSession.swift` | Audits sign in once; UI tests can open at a page (`XCUIApplication.showcase(start:)`) |

## 2. Prerequisites for any capture run

- **Test server** on 127.0.0.1:8012 with the showcase seed: `scripts/browser_test_server.py`.
  - The seed dates everything from the day it runs. A server left up for days drifts: today's program
    day disappears and `programs.day-status` fails on both platforms. Restart it each day
    (`cd client && ../fractal-goals-venv/bin/python ../scripts/browser_test_server.py`), then run
    `node ../apple/scripts/parity-extras.mjs`.
  - The token used earlier is in the session scratchpad, but the audits sign in by themselves.
  - Several recipes need the session in progress that `apple/scripts/parity-extras.mjs` adds.
  - The server serves `client/dist`, so run `npx vite build` in `client/` after any web change, before
    running the web recipe runner or `parity-web.mjs`.
- **Xcode project:** after adding files under `apple/App/`, run
  `cd apple/App && ../Tools/.build/release/xcodegen generate`.
- **Simulator:** the scripts default to "iPhone 17 Pro" (set `GALLERY_DEVICE` to change it). The web recipe
  viewport (402×778) is that device's safe area. Change both together.

## 3. Commands

```sh
# Tier 0 (seconds): run before every commit
node client/scripts/catalog-components.mjs --check
node apple/scripts/check-components.mjs --strict
node apple/scripts/check-native-literals.mjs
node apple/scripts/check-parity.mjs
node apple/scripts/generate-component-specs.mjs --check
node apple/scripts/generate-web-css.mjs --check     # WebCSS.swift: sizes taken from the web's CSS modules
(cd client && npm run lint)

# Specs after any web component, CSS or token change (~25 s)
(cd client && npm run parity:specs)

# Components: web gallery vs iPhone gallery (~2 min with a warm build)
(cd client && npm run parity:diff)                    # then: node scripts/component-diff.mjs --update
(cd client && npm run parity:report)                  # republish the report page

# Only what your change can affect (changed files → catalogue → recipes and specimens)
(cd client && npm run parity:affected)                # list them
(cd client && npm run parity:affected -- --run)       # capture and diff them (one device, light)
(cd client && npm run parity:affected -- --run --full) # both themes, both device sizes: before a commit

# One overlay, for the edit-and-look loop (build skipped when nothing changed)
apple/scripts/surface-peek.sh programs.options [dark]

# Every overlay (RECIPES_ONLY=id,id and RECIPES_THEMES=light narrow it). The app runs the recipes itself
# (apple/App/Sources/RecipeDriver.swift, ~1 min for all, both themes); RECIPES_RUNNER=xcuitest runs them
# through SurfaceRecipeTests with real taps (~11 min), the nightly check. RECIPES_DUMP=1 writes each page's
# accessibility elements (<theme>/<id>.before.txt) for writing new recipes.
(cd client && npm run parity:surfaces)

# Regression
(cd apple/FractalKit && swift test)
cd apple/App && xcodebuild test -project FractalGoals.xcodeproj -scheme FractalGoals \
  -destination "platform=iOS Simulator,name=iPhone 17 Pro" -derivedDataPath ../.build/gallery/derived \
  -only-testing:FractalGoalsUITests/JourneyTests -only-testing:FractalGoalsUITests/SignInJourneyTests \
  -only-testing:FractalGoalsUITests/HeaderScrollTests CODE_SIGNING_ALLOWED=NO
```

After `component-diff.mjs --update`, also run:
- `node client/scripts/catalog-components.mjs`
- `node apple/scripts/check-components.mjs --update-backlog`
- `node apple/scripts/check-native-literals.mjs --update`

## 4. Where things stand (2026-11-30, `feat/device-sync-native-apps`, the fourth pass committed as `3eacf71f`)

- **Components:**
  - 173/178 iPhone specimens match.
  - 65 components are verified `matched`.
  - The backlog has 168 gaps (`apple/parity-backlog.json`, down from 174; originally 186).
- **Near misses** (small text sitting a pixel differently): `select.default`, `templateNameBadge.feed`/`.md`,
  `activitySummaryRail.compact` (+1pt height), `programDayStatusMark.scheduled.sm` (ring anti-aliasing).
- **Overlays:** 33 recipes (up from 24); all non-system `.sheet` presentations are on `.fgModal`.
  - **iPhone 17 Pro (402×874):** **62/66 surfaces match** (31 of 33 recipes pass in both light and dark,
    including all 24 recipes from the prior pass plus `notes.filter-goal`, `notes.create-filter`,
    `sessions.filter-goal`, `sessions.delete`, `goals.detail`, `goals.detail.options`, and `goals.detail.edit`).
  - **iPhone 12 / 16e size (390×844):** **62/62 surfaces match** (all 31 passing recipes × both themes) via
    `PARITY_DEVICE="iPhone 16e"`.
  - **2 open recipes remaining:** `notes.filter-activity` and `sessions.filter-activity` (web's
    `ActivityPickerModal` is a bottom-aligned 12pt-padded sheet sized to content, `378×421` at `12,345` on
    17 Pro, while native `ActivityPicker` currently reuses full-height `PickerDialog`).
- **Literals:** 1,133 across 40 files (from 1,418; originally 3,031). `Programs/ProgramsView.swift` (162 → 0)
  and `SessionDetail/SessionActivityCard.swift` (98 → 0) are now migrated.
  - Biggest remaining files: `SessionDetail/SessionSidePane.swift` (95), `Goals/GoalDetailView.swift` (67),
    `Analytics/AnalyticsView.swift` (63), `Components/FilterPane.swift` (62),
    `Sessions/CreateSessionView.swift` (52), `Goals/GoalActivitiesView.swift` (49),
    `Goals/GoalDetailScreens.swift` (49).
- **Not started:** Step G (enhancements switch); a tier 2 nightly workflow (recipes run only locally); a
  Tooltip specimen (needs a focus step).
- **Intermittent:** `HeaderScrollTests` and `SignInJourneyTests` occasionally fail right after long recipe
  runs (machine load). They pass on re-run. `ParityCaptureTests.testCaptureCatalogue` fails at the Analytics
  category step: the card button isn't found by "Sessions" even with an accessibility label. Investigate with
  `app.debugDescription`.

## 5. What to do next, in order

1. **Follow `planning/iphone-parity-phase-2-2026-11-30.md`'s order of work.** Step 1 (honest literal count)
   is done. Next: the fast loop (W1.1–1.3), then the web style ratchet (W2.1). The items below are the
   recipe and screen work that phase 2's W4 takes over, screen by screen.
2. **Close the 2 open `ActivityPickerModal` recipes** (`notes.filter-activity`, `sessions.filter-activity`)
   by matching `ActivityPickerModal.module.css` (bottom-aligned 12pt-padded sheet on mobile), then continue
   adding recipes towards 60–80:
   - Use `node scripts/catalog-components.mjs` and `apple/parity-backlog.json`'s `recipe:` gaps for the list.
   - Run at both sizes using the single shared setting:
     `PARITY_DEVICE="iPhone 17 Pro" npm run parity:surfaces` and `PARITY_DEVICE="iPhone 16e" npm run parity:surfaces`
     (with `RECIPES_ONLY=<id>` for single-recipe iteration).
   - **Next recipe candidates:**
     - Goal Detail remaining sub-views: Add Child, Move, Convert, Delete, Complete, Review;
     - Session Detail overlays: activity "···" menu, tag editor (`TagPicker`), goal link picker
       (`GoalLinkPicker`), time adjuster, circuit run definition editor;
     - Create Session's plan chooser;
     - Program Day editor (`DayFormSheet`), `PeriodFormSheet`, `ProgramGoalsSheet`, and "Move day";
     - `AttachMenuButton` and `SyncIndicator` status modal.
3. **All non-system iOS `.sheet` presentations are now on `.fgModal`** (done). Only system share sheets
   (`ShareLink`, `ShareSheet`) remain on `.sheet`.
4. **Step E, screen migration.** Continue through the biggest literal files one at a time:
   - `SessionDetail/SessionSidePane.swift` (95), `Goals/GoalDetailView.swift` (67),
     `Analytics/AnalyticsView.swift` (63), `Components/FilterPane.swift` (62),
     `Sessions/CreateSessionView.swift` (52), `Goals/GoalActivitiesView.swift` (49),
     `Goals/GoalDetailScreens.swift` (49).
   - Replace hand-built buttons, badges, tabs, fields, cards and headers with the primitives (`.fg`,
     `.fgHeader`, `FGBadge`, `FGToggleTabs`, `FGTextField`, `FGCard`, `FGSectionHeader`…).
   - Replace other sizes with `ComponentSpecs` or tokens, or name web-CSS one-offs (like `NotesFilterWeb`).
   - Verify with `apple/scripts/parity-capture.sh` (side-by-side screens) and the journeys.
   - Lower the budget with `--update`.
5. **Step F, more composites.** Add specimens using the props each is given in real use (see the summary
   rail's compact specimen):
   - **NoteCard:** needs a router and `TimezoneProvider` around the gallery; wrap the specimen.
   - **Others:** ChartLegendPanel, GoalHierarchyList, PrescriptionEditor, MetricValueEditor, ActivityTagEditor,
     SessionItemCardPrimitives, CalendarHeatmap, CompletionButton (the native one is GoalDetailView's
     `completionButton`).
   - **Already specified but unmapped natively:** ChartLoading, ChartError, ChartTitle, CompletionButton and
     MarkdownNoteContent. NoteMarkdown is the note-card version, so compare it inside a NoteCard specimen.
6. **Fix the near misses** if cheap. Template badge and Select text placement are probably a baseline offset
   between CoreText and Chrome for DM Sans at 11–16pt with fixed line boxes.
7. **Tier 2 nightly workflow** (plan §CI cost). A macOS job that:
   - starts the test server and seeds it;
   - builds `client/dist`;
   - runs `npm run parity:diff` and `npm run parity:surfaces`;
   - publishes the report (as a CI artifact);
   - fails on ratchet drops.
8. **Step G:** an `Enhancements` switch in FractalFeatures (on by default, off in all captures), and
   `enhancements` entries in the catalogue (`affordance` or approved `deviation`, only on `matched`
   components; `check-components` already enforces those rules).

## 5b. Device sizes

- **The user tests on an iPhone 12** (390×844pt, 3×; safe area 47 top, 34 bottom). That's the size the web
  specs are measured at (390pt, 3×), so the component gallery results apply to it directly.
- **Single shared setting (`client/scripts/lib/parityDevices.mjs`):** set `PARITY_DEVICE` (or
  `GALLERY_DEVICE`, default `iPhone 17 Pro`) so `surface-recipes.mjs`, `surface-capture.sh`, and
  `surface-diff.mjs` all use the same simulator, web viewport, and safe-area insets:

  ```sh
  # iPhone 17 Pro (402×874, safe area 62/34)
  (cd client && npm run parity:surfaces)

  # iPhone 12 / 16e size (390×844, safe area 47/34)
  (cd client && PARITY_DEVICE="iPhone 16e" npm run parity:surfaces)
  ```

- **Verified at 390×844:** all 31 passing recipes (62/62 surfaces, both themes) match within 2pt on
  `iPhone 16e` as well as `iPhone 17 Pro`.
- **Fixed width to watch:** `FGToggleTabs` at size `.header` is 240pt wide, as on the web. It's used on
  Programs and Manage Activities, and leaves less room beside it on narrower phones.

## 6. Lessons that cost time (don't relearn them)

**Measuring the web**
- Measure what the web renders. The app loads DM Sans at 400–600, so declared 700 draws at 600 (the
  extractor records the rendered weight).
- Inline text boxes are the text's height, not the line height.
- Several web components set their own one-off sizes (`builderModal`, the create menu's min-width,
  DeleteConfirmModal's inline 15px margins). Read the component's CSS before assuming the shared one.
- Specimens must use the props each component is given in real use. Context changes the look (the compact
  summary rail; the note card's markdown).
- The web gallery renders inside `ThemeProvider`, or contrast-adapted colours are wrong.
- Inline specimens are top-aligned for capture. Never make them flex items; that changed a select's layout.
- Clip overflow sideways (a sheet handle's touch area widened the page).
- Spacing between parts comes from their measured positions (`SpecBox.space(to:)`, `space(toRight:)`).
  Never subtract heights: that put a text area's label under its field.

**Drawing natively**
- Border-box: borders take space (`specFrame` adds them; panels pad by `borderWidth`).
- The web's line height becomes half-leading, negative when tighter (`specText`).
- Apply `letterSpacing` (`specText`/`specLabel` do).
- Apply opacity to a composited group (`.compositingGroup()`); CSS fades the whole element.
- Use `BareButtonStyle`, not `.plain`, which dims disabled content a second time.
- Native gallery captures must be sRGB (`preferredRange = .standard`); the default P3 shifts every colour.
- A vertical `TextField` reports one row as its ideal height. Give it an exact height for its rows.
- SwiftUI `.popover` always draws an arrow on iPhone. Use `.fgDropdown`.
- `.offset` doesn't move a view's frame; position with padding where frames matter.
- `BottomSheet` contents stop above the home indicator; the panel runs under it.

**UI tests and recipes**
- The recipe driver activates elements through the app's accessibility tree, as VoiceOver does. A view tapped
  with `.onTapGesture` can't be activated: use `.onActivate` on a leaf view, or tap the card and put
  `.accessibilityAction(.default, …)` on its name (`CatalogueCard`). Never put an accessibility action on a
  view with buttons in it: it passes down and overrides them.
- Keep the test server fresh (restart it daily): the seed dates program days from the day it ran.
- `element.tap()` on something "not hittable" ends the whole test. Tap by coordinate after scrolling it into
  view (see `SurfaceRecipeTests.tap`).
- `.paritySurface` markers sit behind content; an overlay on top made buttons unhittable.
- The UI-test session persists in a file. `FRACTAL_UI_SESSION=memory` gives a clean, unsaved one (the
  sign-in journey uses it).
- `RootView.swift`'s `testingScheme` pins the theme in UI tests (`FRACTAL_UI_THEME`).
- `Route.page` maps web paths to native screens. Check a path maps before using it as a recipe start.
- Accessible names must match the web's. Fixing names fixed two long-failing journeys.

**Process**
- The literal ratchet will catch your own additions, including named constants. Prefer a primitive or
  spec. Failing that, cite the web rule on the constant's line (`// web: client/src/…/X.module.css .selector`);
  the check verifies the file exists. Renaming a literal doesn't lower the count.
- `test-without-building` can run a stale UI-test bundle. Run `build-for-testing` first, as the scripts do.
