# iPhone ↔ mobile-web parity: handoff for the next agent

Read this with `planning/iphone-component-parity-system-2026-11-30.md` (the plan and its progress log) and the
"Components and the process for parity work" section of `apple/PARITY.md` (the rules every change follows).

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
(cd client && npm run lint)

# Specs after any web component, CSS or token change (~25 s)
(cd client && npm run parity:specs)

# Components: web gallery vs iPhone gallery (~2 min with a warm build)
(cd client && npm run parity:diff)                    # then: node scripts/component-diff.mjs --update
(cd client && npm run parity:report)                  # republish the report page

# Overlays (~6 min both themes; RECIPES_ONLY=id,id for some)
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

## 4. Where things stand (2026-11-30, as of commit `037b29ce`)

- **Components:**
  - 173/178 iPhone specimens match.
  - 65 components are verified `matched`.
  - The backlog has 183 gaps (`apple/parity-backlog.json`).
- **Near misses** (small text sitting a pixel differently): `select.default`, `templateNameBadge.feed`/`.md`,
  `activitySummaryRail.compact` (+1pt height), `programDayStatusMark.scheduled.sm` (ring anti-aliasing).
- **Overlays:** 14 recipes; 22/28 recipe × theme surfaces match. Open:
  - `programs.day-status`: the panel matches, but sits 29pt high. That's the Program day sheet's own layout
    above the trigger (`ProgramDaySheet` in `ProgramsView.swift`); fix the sheet, not the dropdown.
  - `analytics.saved`: 32pt shorter. `SavedAnalyticsSheet` (AnalyticsView.swift) doesn't match
    `analytics/AnalyticsViewsModal`'s contents.
  - `programs.options`: the native `ProgramSheet` (`ProgramForms.swift`) is a `NavigationStack` in an iOS
    `.sheet`. The web's ProgramOptionsModal is a card modal of 386×686. Rebuild it as a `WebModal` presented
    with `.fgModal`, replacing its sub-pages' navigation with the web's in-modal views.
- **Literals:** 1,529 (from 3,031).
  - Biggest files: `Programs/ProgramsView.swift` (197), `SessionDetail/SessionActivityCard.swift` (98),
    `SessionDetail/SessionSidePane.swift` (95), `Notes/NotesFilterPane.swift` (73),
    `Analytics/AnalyticsView.swift` (67), `Goals/GoalDetailView.swift` (67).
- **Not started:** Step G (enhancements switch); a tier 2 nightly workflow (recipes run only locally); a
  Tooltip specimen (needs a focus step).
- **Intermittent:** `HeaderScrollTests` and `SignInJourneyTests` occasionally fail right after long recipe
  runs (machine load). They pass on re-run. `ParityCaptureTests.testCaptureCatalogue` fails at the Analytics
  category step: the card button isn't found by "Sessions" even with an accessibility label. Investigate with
  `app.debugDescription`.

## 5. What to do next, in order

1. **Nothing is waiting to be committed.** This pass was committed as `037b29ce` (2026-11-30). Earlier passes
   in this series: `18ebd973` (steps A, B), `0e532b40`, `30ce9a8c` and `00b21bde` (step C batches),
   `68039c64` (dropdowns, day status marks), `c783edbf` (first pass of D, E, F). Start from a clean tree;
   commit only when the user asks.
2. **Close the three open recipes** (section 4), then add recipes until most of the 58 catalogued overlays
   are covered.
   - Use `node scripts/catalog-components.mjs` and `apple/parity-backlog.json`'s `recipe:` gaps for the list.
   - Each recipe is an `open` page (a web path under the showcase root), `steps` (`tap.button`/`tap.text`
     with the accessible name's start, or `tap.day: today`) and a `surface` (modal, sheet, dropdown).
   - **Web side:** if the overlay's root lacks `data-parity-surface`, add it. It's a harmless attribute; see
     Modal.jsx, ResponsiveSidePane.jsx, DropdownMenu.jsx, ProgramDayStatusMenu.jsx and NavigationHeader.jsx.
   - **Native side:** present modals with `.fgModal`, menus with `.fgDropdown`, sheets with `BottomSheet`.
     Those mark themselves with `.paritySurface`.
   - **If the native step can't find the element,** the accessible names differ. Make the native one match
     the web's (`.accessibilityLabel`). Names are part of parity.
   - Run `npm run parity:surfaces`, or `node scripts/surface-recipes.mjs --only <id>` plus
     `RECIPES_ONLY=<id> apple/scripts/surface-capture.sh`, then `node scripts/surface-diff.mjs`.
   - **Candidates, each probed or known to exist on web:**
     - goal detail and its Options/Edit/Add Child views (the web's goal detail is its own modal; add
       `data-parity-surface` to it first);
     - Manage Metrics and Manage Tags (Manage Activities);
     - the session detail activity "···" menu, tag editor, goal link picker and time adjuster;
     - notes and sessions filter pickers (OptionSelectionModal / ActivityFilterModal);
     - Create Session's plan chooser;
     - program day "Move day" and the block and day editors;
     - Settings sections (SettingsModal);
     - AttachMenuButton;
     - GoalHierarchySelectionModal.
3. **Move the remaining iOS `.sheet` presentations onto `.fgModal`,** each matching its web counterpart's
   `mobilePresentation`:
   - `Programs/ProgramsView.swift` (`.sheet(item: $sheet)`);
   - `Goals/GoalChartsCarousel.swift` (`addSheet`);
   - `SessionDetail/SessionActivityCard.swift` (`GoalLinkPicker`);
   - `SessionDetail/SessionTagEditor.swift`;
   - `SessionDetail/CircuitRunCard.swift` (definition editor and `CircuitTagPicker`);
   - `Components/SyncIndicator.swift`.

   Several wrap a `NavigationStack`; replace that with the web's in-modal flow. System share sheets
   (`ShareLink`, `ShareSheet`) are fine as they are.
4. **Step E, screen migration.** Take the biggest literal files one at a time:
   - Replace hand-built buttons, badges, tabs, fields, cards and headers with the primitives (`.fg`,
     `.fgHeader`, `FGBadge`, `FGToggleTabs`, `FGTextField`, `FGCard`, `FGSectionHeader`…).
   - Replace other sizes with `ComponentSpecs` or tokens.
   - Where the web sets a one-off value in a component's CSS, name it after its source (see
     `DeleteConfirmView.Web`), so it's traceable.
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
- **The surface recipes have only run on the iPhone 17 Pro** (402×874; safe area 62/34). The web recipe
  viewport (402×778) and `surface-diff.mjs --safe-top 62` are tied to that model.
- **To check the user's size,** run on a 390pt simulator (the iPhone 16e is the same size; add it in Xcode if
  it's missing):

  ```sh
  GALLERY_DEVICE="iPhone 16e" apple/scripts/surface-capture.sh
  (cd client && node scripts/surface-recipes.mjs --width 390 --height 763 && node scripts/surface-diff.mjs --safe-top 47)
  ```

  Better still, make the device a single setting the three scripts share.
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
- `element.tap()` on something "not hittable" ends the whole test. Tap by coordinate after scrolling it into
  view (see `SurfaceRecipeTests.tap`).
- `.paritySurface` markers sit behind content; an overlay on top made buttons unhittable.
- The UI-test session persists in a file. `FRACTAL_UI_SESSION=memory` gives a clean, unsaved one (the
  sign-in journey uses it).
- `RootView.swift`'s `testingScheme` pins the theme in UI tests (`FRACTAL_UI_THEME`).
- `Route.page` maps web paths to native screens. Check a path maps before using it as a recipe start.
- Accessible names must match the web's. Fixing names fixed two long-failing journeys.

**Process**
- The literal ratchet will catch your own additions. Prefer a primitive or spec; failing that, name the web
  source.
- `test-without-building` can run a stale UI-test bundle. Run `build-for-testing` first, as the scripts do.
