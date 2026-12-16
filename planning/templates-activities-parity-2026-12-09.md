# Templates and Activities: a parity and polish pass (2026-12-09)

## Context

You compared the iPhone (the "Fractal Review" simulator) with mobile web at 440pt on your real data, and found five problems:
1. **The template editor is cramped on both platforms.** Margins are wide, and the sections have no room.
2. **Adding an activity to a template is broken on the iPhone and poor on the web.** On the iPhone the picker draws inside
   the editor, over its contents, with two titles on top of each other. On the web it opens inline inside the section.
   On mobile web it should open as a modal on top.
3. **Opening Manage Activities slides the whole screen across**, and its loading text breaks the page's grid.
4. **Manage Metrics needs a parity pass.** The × (multiplicative), + (additive) and input-type tags and the activity
   counts are wrong or missing.
5. **Manage Tags needs a parity pass.** The iPhone says "Not used yet" for every tag and hides the actions behind "…".

Two items carried over from earlier are included:
- **Math keys:** the web's + − × ÷ ( ) keys for number fields, which the iPhone's number pad can't type.
- **A web bug:** the template editor shows "Total Duration: NaN minutes".

## What I found (causes)

- **Template editor margins (web).** Three paddings stack at phone width:
  - the modal body's 16pt (`atoms/Modal.module.css` `.body` at ≤768px);
  - the editor's own content area, 20pt (`TemplateBuilderModal.module.css` `.contentArea`, `padding: lg 20px`);
  - each section card's 14pt.

  That leaves sections about 300pt of a 440pt screen. The iPhone copies the same stack (`TemplateWeb.bodyPadX` plus
  `WebModal` padding).
- **Template section header (iPhone).** At ≤768px the web stacks the name, duration, item count and "Opens in" above the
  control buttons (`.sectionHeader { flex-direction: column }`). The iPhone keeps them side by side in
  `TemplatesView.swift` `section(_:)`, which squeezes the name into "Hand Healt h".
- **Add activity (iPhone).** `TemplateBuilderSheet` draws `FGActivityPickerModal` in an `.overlay` inside the editor
  modal. It has no presentation of its own, so it draws into the editor and both titles overlap. It's also the
  multi-select "Apply (n)" picker, where the web adds an activity with one tap.

  Session Detail already has the right design: a bottom sheet wrapping the shared `FGActivitySelector`, with one tap to
  add, the circuits tab, create, copy, and the section's default group (`SessionDetailView.swift`, around line 333).
- **Add activity (web).** The template editor shows `ActivitySelectorPanel` inline inside the section. At phone width the
  Session page already wraps the same panel in `ModalBackdrop` + `.mobileSelectorSheet`
  (`sessionDetail/SessionSection.jsx:408-421`).
- **Manage Activities wipe.**
  - The Sessions page's "Manage Activities" button pushes with a normal slide (`SessionsView.swift:112`, no
    `swapPage`).
  - `ActivitiesModel` is rebuilt on every visit, so the page loads from scratch each time. It's not kept in `pages` the
    way the main pages are (`RootView.swift`).
  - While loading, the page shows plain text instead of the shared `FGLoadingState`, the web's `LoadingState`.
- **Manage Metrics.**
  - `ManageMetricsSheet` (`ActivitySheets.swift`, from line 493) draws × and + with `FGBadge`'s default round grey style.
    The web's `.badge` is a small brand-coloured tag (2xs, 600, brand at 15%, small radius).
  - The iPhone leaves out the input-type tag (for example "integer") and the "N activities" count.
  - Its type is larger than the web's.
  - In the form, each checkbox's description should sit beside its label, and the three trend options should be on one
    row.
- **Manage Tags.**
  - `ManageTagsSheet` (`ActivitySheets.swift`, around lines 718 and 915) reads `usage_count` and `instance_count`. The
    API (the same `GET …/activity-tags` the web calls) sends `usage` (`tagged_instances`, or `instances` + `sets`) and
    `activities` ([{id, name, instances}]). So every tag shows "Not used yet", and the Used and Unused filters are
    wrong.
  - The web shows each tag's actions on the row (↑ ↓ Merge… Archive Delete) and "N instances" at the right; the
    iPhone uses a "…" menu.
  - The search placeholder differs: "Search tags or activities" on the web.

## Grade: these screens today

| Area | Grade | Why |
|---|---|---|
| Template editor (both) | **D** | Triple margins leave sections cramped; the iPhone header wraps names letter by letter; a NaN total on the web |
| Adding activities to a template | **F** (iPhone) / **C−** (web) | iPhone: overlapping, unusable; web: an inline panel too tight for a phone |
| Manage Activities navigation and loading | **C** | Slide wipe, a full reload each visit, a loading state that isn't the shared one |
| Manage Metrics | **C** | Wrong badge style; missing type tag and usage counts; form layout differs |
| Manage Tags | **D** | Usage data wrong (functionally misleading), actions hidden, filters broken |
| Number entry (math keys) | **D** | The iPhone can't type an expression at all |
| Measurement | **C** | Recipes exist, but nothing checks usage text or badge styles, and there's no recipe for the template picker as a modal |

**Overall: D+.**

## The plan (S+)

### 1. Template editor: room for the sections (web, then iPhone)
- **Web:**
  - at ≤768px, `.contentArea` drops its own horizontal padding, so the modal body's 16pt is the only margin;
  - fix "NaN minutes": treat a missing section `duration_minutes` as 0 when summing (find the sum in
    `TemplateBuilderModal.jsx`);
  - add a unit test for the total.
- **iPhone:**
  - the same single margin (`TemplatesView.swift` `TemplateWeb.bodyPadX`, cited to `.contentArea`'s phone rule);
  - the section header stacks as the web's phone layout does: name and duration tag on one row, then "N items" and
    "Opens in …", then the control row (pencil, ↑, ↓, ×) at `.controlButton` size (6/10 padding, xs);
  - the duration becomes a tag (`.sectionDurationLabel`), not loose text.
- **Accept:**
  - `templates.edit` on both platforms: no section name wraps mid-word, sections are at least 360pt wide at 402pt, and
    moved parts are under 5;
  - your side-by-side check on the simulator.

### 2. Adding an activity to a template opens a picker modal (both)
- **iPhone:**
  - extract Session Detail's add-activity sheet into one shared `FGActivitySelectorSheet` (`FractalUI/Components`), and
    use it from both places;
  - in the template editor it's presented with `.fgModal`:
    - one tap adds an activity, and the sheet closes;
    - the Activity Circuits tab, with create and copy as already wired (`circuitCopySource`,
      `creatingCircuitForSection`);
    - it opens in the section's default group;
  - remove the `.overlay` picker.
- **Web:** at phone width (`useIsMobile`), the template editor wraps its `ActivitySelectorPanel` the way
  `SessionSection.jsx` does. Extract that wrapper (`ModalBackdrop` + sheet, `data-parity-surface="modal"`) into
  `common/MobileSelectorSheet.jsx` and use it in both places. Desktop stays inline.
- **Recipes:**
  - `templates.add-activity` (the picker modal, both platforms, surface `modal`);
  - `templates.add-circuit` moves to the modal surface.
- **Accept:**
  - both platforms show the picker as a modal on top, with no overlap;
  - adding an activity or circuit lands it in the section;
  - recipe frames pass, with no missing or extra parts.

### 3. Manage Activities: no wipe, no broken grid (iPhone)
- The Sessions page's "Manage Activities" button, and every other link to Activities or Templates, navigates with
  `swapPage`, as the main pages do.
- The Activities and Templates models are kept in `pages`, as Goals and Programs are, so returning is instant.
- While genuinely loading, show `FGLoadingState(variant: .page)` inside the grid and toolbar, not over them.
- **Accept:**
  - no slide on entry;
  - the grid stays drawn;
  - a second visit shows data immediately;
  - `page.activities` and `page.templates` frames pass.

### 4. Manage Metrics parity (iPhone)
- **Rows:**
  - name;
  - the badges: × when multiplicative, + when additive, and the input type when it isn't "number". They use
    `FGBadge(variant: .info, size: .sm, pill: false)`, checked against `.badge`; if the spec differs, add the variant to
    `FGBadge`;
  - Copy and Delete on the right;
  - the unit, then "N activities" (`activity_count`, shown when above 0, in 2xs tertiary);
  - type sizes from `ManageMetricsModal.module.css`.
- **Form:**
  - each checkbox row is the checkbox, its bold label, then the hint beside it, wrapping under the hint;
  - Trend direction's three radios on one row;
  - field heights and labels from the web's CSS.
- **Accept:** `activities.manage-metrics` moved parts under 5, no missing or extra parts, no painted differences on the
  badges.

### 5. Manage Tags parity (iPhone)
- **Data:**
  - read `usage` (`tagged_instances`, else `instances + sets`) and `activities` as the web does (`resultCount`,
    `usageLabel`);
  - rows say "Used on A, B…" (one line, truncated) and "N instances", or "Archived";
  - the Used and Unused filters use the same count;
  - the activity filter matches by `activities[].id`.
- **Layout:** each row shows the colour dot, then the name with "Used on…" under it, then "N instances" at the right.
  Under them sit the inline actions: ↑ ↓ Merge… Archive or Restore, Delete. They're the web's buttons, with the web's
  names ("Move X earlier", …), replacing the "…" menu.
- The search placeholder becomes "Search tags or activities".
- **Accept:**
  - `activities.manage-tags` shows real usage on both platforms (the seed tags need usage: add tagged instances in
    `parity-extras.mjs` if the seed has none);
  - no missing or extra parts.

### 6. Math keys (iPhone)
- When a number field is focused, the keyboard's Done bar also shows + − × ÷ ( ) and the "= result" key, as the web's
  `MathKeyBar` does:
  - the keys insert at the caret;
  - "= result" replaces the text with the result;
  - leaving the field evaluates an expression it still holds.
- One evaluator in `FractalDomain`, tested against the web's cases (export from `MathKeyBar`'s evaluator, as other
  shared cases are).
- Applies to the session metric fields, plan values and template item plans; they share `metricKeyboard`.
- The web's "Show math keys" toggle becomes a recorded deviation: the keys are always in the iPhone's keyboard bar.

### 7. Measure and land
- Full suite on both platforms (fresh seed, local date, extras), then the `parity-assess` table.
- `swift test`, the iOS build and every check.
- Web: vitest for the template total and the mobile picker.
- Install on your phone, and on the review simulator for your side-by-side pass.
- Commit per item once you've reviewed it.

## Order
1. Item 2 (the broken picker).
2. Item 1 (editor room) and item 3 (navigation).
3. Items 4 and 5 (metrics and tags).
4. Item 6 (math keys).
5. Item 7.

The web changes in items 1 and 2 go in with their iPhone counterparts, so each recipe compares like with like.

## Critical files
- **Templates:**
  - `apple/FractalKit/Sources/FractalUI/Activities/TemplatesView.swift`;
  - web `client/src/components/modals/TemplateBuilderModal.jsx` and `.module.css`.
- **Picker:**
  - `FractalUI/Components/ActivitySelector.swift`;
  - `FractalUI/SessionDetail/SessionDetailView.swift` (the sheet to extract);
  - web `components/common/ActivitySelectorPanel.jsx`, `components/sessionDetail/SessionSection.jsx`.
- **Activities:**
  - `FractalUI/Activities/ActivitiesView.swift`, `ActivitySheets.swift` (`ManageMetricsSheet`, `ManageTagsSheet`);
  - `FractalUI/Sessions/SessionsView.swift`;
  - `FractalUI/Root/RootView.swift`.
- **Math keys:**
  - `FractalUI/SessionDetail/SessionActivityCard.swift` (`metricKeyboard`), `FractalUI/Primitives/SpecStyle.swift`
    (`keyboardDoneBar`);
  - web `components/common/MathKeyBar.jsx`.
- **Recipes and data:** `tests/fixtures/surface_recipes.json`, `apple/scripts/parity-extras.mjs`,
  `apple/parity-deviations.json`.

## Verification
- **Recipes** on both platforms for:
  - `templates.edit`, `templates.add-activity` and `templates.add-circuit`;
  - `page.activities` and `page.templates`;
  - `activities.manage-metrics` and `activities.manage-tags`.

  Before and after checklists, then a full run at the end with the `parity-assess` table.
- **Tests:**
  - `swift test`, including new tests for the math evaluator and tag usage parsing;
  - web vitest for the template total and the mobile picker wrapper;
  - all parity checks and budgets.
- **Simulator:** I install with `apple/scripts/sim-install.sh`, then screenshot each changed screen with `--shot`
  alongside the web at the same width. You then repeat the five screens from your screenshots on your account and send
  them back.

When approved, saved to `planning/templates-activities-parity-2026-12-09.md`.
