# Hand-off to Agent B: finish the Templates and Activities pass (2026-12-09)

You're taking over from Agent A. Work in the main checkout on branch `feat/device-sync-native-apps`. Commit only
when the user asks.

## Read first
- `CLAUDE.md`, and the process in `apple/PARITY.md` ("Components and the process for parity work").
- `planning/templates-activities-parity-2026-12-09.md`: the approved plan (items 1–7). Most of it is done; see below.

## State: everything below is UNCOMMITTED in the working tree
Since the last commit (`fe2f71e0`), Agent A made these changes. Review them with `git diff`:
- **Create Session.** It waits for templates, programs and today's program days before picking a default source,
  so there's no flash of the template list. `CachedRead` gained `settled`. There's a test,
  `CreateSessionLoadingTests`.
- **Keyboard.** `keyboardDoneBar()` (`SpecStyle.swift`) puts a Done bar and swipe-to-dismiss on every page and
  modal.
- **Math keys.** `metricKeyboard(duration:text:)` adds + − × ÷ ( ) and "= result" to the keyboard bar for number
  fields (`SessionActivityCard.swift`, `MathKeys` and `EditingField`). Plan fields store an expression as its
  result. There are tests (`MathKeyResultTests`).
- **Programs Days view.**
  - The navigator rows are sized from the web's CSS.
  - `plan-occurrences` is fetched: `ProgramCalendarModel.planOccurrences`, `occurrenceDates`, `isPlanned`.
  - The week, date strip, field, heading and save names match the web's.
  - The plans-shown announcement is added.
  - The overview stats are sized from the web's CSS.
- **Recipe driver.**
  - Elements in a nested region count towards the outer one (`hostedElements` panels).
  - Editing ends before a tap, toggle, select or press.
- **Test setup.**
  - The seed uses this machine's local date.
  - `parity-extras.mjs`:
    - works on its first run;
    - uses the local date;
    - adds a used tag ("ear-training").
  - The recipe option `"running": "none"` closes the running session for the Create Session recipes.
  - The web runner separates block text when reading a message.
- **Deviations** (`apple/parity-deviations.json`): Sign in, the Required message, and the math keys toggle. All are
  approved by the user.
- **Plan item 2 (adding an activity to a template).**
  - **iPhone:** `TemplateActivityPicker` in `TemplatesView.swift` is shown with `.fgModal(presentation: .sheet)`.
    It adds with one tap, and has the circuits tab, create and copy, "Set as Default", and opens in the section's
    default group. `FGActivitySelector` gained `initialBrowseGroupId`, `onSelectGroup` and `selectedGroupId`, a
    radio check in one-tap mode, and the `activity-picker` region.
  - **Web:** at phone width the picker opens in `common/MobileSelectorSheet.jsx`; the Session page uses the same
    sheet.
- **Plan item 1 (template editor).**
  - Web: at ≤768px `.contentArea` has no side padding; the NaN total is fixed (`totalTemplateMinutes`, with a
    test).
  - iPhone: a single margin; the section header stacks; the duration is a tag; the footer is pinned.
- **Plan item 3 (navigation).** Links to Activities and Templates use `swapPage`. Both models are kept in `pages`.
  `FGLoadingState(.page)` shows while loading.
- **Plan item 4 (metrics).** Brand badges for × and + and the input type, "N activities", the checkbox and hint
  layout, and the radios on one row.
- **Plan item 5 (tags).**
  - Real usage (`usage`, `activities`), with filters that use it.
  - The inline actions (↑ ↓ Merge… Archive or Restore, Delete) use the correct endpoints: `/order`,
    `/merge-preview` and `/merge`, `/impact` and `/hard-delete`.
  - Merge mode with its panel, and the merge and delete confirmations.
  - The web's names.
  - There are tests (`ActivityTagCatalogTests`).
- **Activities and Templates pages.** The cards no longer leak the button trait. Activity names are headings, and
  each page has its hidden heading.

`swift test` passes (224 or more), and so do all the checks. The literal and reuse budgets are below their limits;
run `--update` to lower them.

## What's left
1. **Fix which modal the driver measures** (verified at the end of Agent A's session). With the template picker
   sheet open over the template editor, `RecipeDriver` measures the editor's `parity.modal` marker, not the sheet's:
   - the frame is still 194pt taller and 228pt higher than the web's;
   - after Agent A removed the sheet's inner `.paritySurface("modal")` in `TemplateActivityPicker`
     (`TemplatesView.swift`), the parts moved from about 20pt to about 117pt off.

   Fix:
   - restore that inner marker;
   - make `RecipeDriver.visibleParts`/`capture` pick the topmost presented marker (the most recently presented
     cover, not tree order);
   - re-run `templates.add-activity`, `templates.add-circuit`, `session.add-activity` and
     `activities.associate-goals`.

   `templates.add-circuit` now finds its `activity-picker` region, which is on `FGActivitySelector` itself. But it
   measures 162pt shorter than the web's, and "Close activity picker" is missing from it: on the web the close
   button sits inside the picker root. Put the iPhone's close button inside the region too, or move the region
   marker to the sheet's content.
2. **Template item rows** (`templates.edit`): each activity row's move, Plan and remove controls are 50–95pt off.
   Port the web's phone layout for `.sectionItem` from `TemplateBuilderModal.module.css` into
   `TemplatesView.swift` `itemRow`.
3. **`page.templates`**: the Sort picker's name ("Sort"), and the remaining 2 extra parts.
4. **`activities.manage-metrics`**: one extra field (`field:default value`), and fields 9pt in on each side. Match
   the form's padding to `ManageMetricsModal.module.css`.
5. **`create-session.program-day`** still fails on the web in the full run. Investigate.
6. **Measure:**
   - a full run on both platforms against a fresh server (`BROWSER_SERVER_PORT=8019`; run
     `cd client && node ../apple/scripts/parity-extras.mjs`);
   - the `parity-assess` table;
   - `swift test`, the iOS build, `check-components`, `check-parity`, `check-native-literals`,
     `check-native-reuse` and `generate-web-css --check`, plus web vitest and eslint on the changed files;
   - rebuild `client/dist` before the web runs.
7. **Install and report:**
   - install with `DEVELOPMENT_TEAM=344AVV2W9Y apple/scripts/device-install.sh https://my.fractalgoals.com --device
     BiLlWaRkEr`;
   - on the review simulator, run `apple/scripts/sim-install.sh` (screenshots with `--shot`);
   - then report to the user with before and after numbers.

## Rules
- Fix shared components first.
- No hand-set sizes: use specs, `WebCSS`, or constants cited to the web's CSS (full `client/src/...` paths).
- Budgets only fall.
- No deviation without the user's approval.
- Don't `--update` scores to hide a drop.
