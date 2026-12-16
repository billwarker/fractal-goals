# Web Atom Migration Plan (W2.3)

Inventory of all **400** raw `<button>`, **140** raw `<input>`, and **42** raw `<select>` elements outside
`client/src/components/atoms/`, ordered in the W4 screen sequence (`planning/iphone-parity-phase-2-2026-11-30.md`).
No call sites were migrated in this pass; each screen will migrate alongside its W4 native completion pass
and be verified by the visual sweep.

> [!NOTE]
> New atom variants were added (`Button` `size="xs"`, `variant="link"`, `variant="dangerOutline"`,
> `variant="chip"` with `active`; `Input` and `Select` `size="sm"`, `bare`, and `unstyled`), with unit tests in
> `StandardizationAtoms.test.jsx` and gallery specimens in `client/src/gallery/specimens.jsx`.
> Component specs were regenerated via `cd client && npm run parity:specs` (189 → 197 specimens; 0 changes to existing specimens).

## Atom variant gaps filled

| Atom | Gap observed across raw elements | New variant / prop added | Specimens added |
|---|---|---|---|
| `Button` | Dense toolbar, math-key, cascade, rail, back, collapse, and chip buttons were shorter than `sm` (32px/44px) | `size="xs"` (`26px` min-height, `--font-size-2xs`, `--spacing-xs`/`--spacing-sm`) | `button.secondary.xs` |
| `Button` | Inline text actions (`linkButton`, `nav-text-link`, "View plan", "Forgot password?", "Clear") | `variant="link"` | `button.link.sm` |
| `Button` | Secondary destructive actions ("Remove from this date", outline delete/reset buttons) | `variant="dangerOutline"` | `button.dangerOutline.sm` |
| `Button` | Filter/mode chips (`sessions-query-chip`, analytics filter chips, saved filter chips, date chips) | `variant="chip"` + `active` (`aria-pressed`) | `button.chip.sm`, `button.chip.sm.active` |
| `Input` | Inline metric fields, search inputs, and dense filter inputs bypassed `Input` due to `15px` font and `.container` bottom margin | `size="sm"` + `bare` | `input.sm`, `input.bare` |
| `Select` | 42 inline `<select>` elements in sidebars, charts, and toolbars bypassed `Select` due to `15px` font and `.container` bottom margin | `size="sm"` + `bare` | `select.sm` |

Existing atoms already covering the remaining raw controls:
- **41 raw `<input type="checkbox">` + 9 raw `<input type="radio">`** → existing `Checkbox` and `Radio` atoms.
- **Icon-only / close / remove buttons** → existing `IconButton` (`ghost`, `plain`, `subtle`, `danger`), `CloseButton`, `RemoveButton`, `DeleteButton`, `DisclosureButton`.
- **10 `<input type="color">` + 1 `<input type="file">`** → native browser pickers; keep as raw (or wrap in a dedicated `ColorInput` atom later if desired).

---

## Per-screen migration plan (W4 order)

### 1. Session Detail (`components/sessionDetail/`, `components/circuits/`, `pages/SessionDetail.jsx`) — **DONE (2026-12-01)**
- **Counts:** 50 of 52 raw controls migrated (`25 <button>`, `21 <input>`, `4 <select>`); 2 native `<input type="color">` pickers intentionally kept in `ActivityTagEditor.jsx` and `CircuitScopeTagEditor.jsx`.
- **Verification:** `npm run lint` (0 warnings), `./run-tests.sh frontend` (513/513 files, 3,107 tests), `npm run sweep:quick` (113/113 checks passed), and pixel-diffed against `eae90c70` (see **Measured Before/After Visual Review** below).
- **Migrations:**
  - Order rail arrows (`↑` / `↓`), close/remove icons, options `···` trigger → `IconButton` (`variant="subtle"` / `ghost`, `size="sm"`). *Visible:* minor (normalizes border/hover).
  - Timer Start / Reset / Complete buttons → `Button` (`primary` / `secondary` / `success`, `size="sm"`). *Visible:* minor (radius `3px` → `--border-radius-md` unless kept compact).
  - Math keys (`MathKeyBar`), cascade pills (`MetricCascadeButton`), `±` time adjust → `Button` (`variant="secondary"`, `size="xs"`). *Visible:* minor (consistent height/padding).
  - `+ Add Set`, `+ Add Round` → `AddItemButton` or `Button` (`variant="secondary"`, `size="sm"`). *Visible:* none / minimal.
  - Metric value inputs (`MetricValueEditor`, `CircuitMemberMetrics`), time fields, relative adjustment input → `Input` (`size="sm"`, `bare`). *Visible:* minor (consistent focus ring & padding).
  - Predefined metric `<select>` & progress chart activity `<select>` → `Select` (`size="sm"`, `bare`). *Visible:* minor (consistent chevron & border).
  - Tag checkboxes / radios in `ActivityTagEditor` / `CircuitTagControls` → `Checkbox` / `Radio`. *Visible:* none.

### 2. Goals & Goal Detail (`pages/FractalGoals.jsx`, `components/flowTree/`, `components/goalDetail/`, `components/goals/`, `components/goalCharts/`) — **DONE (2026-12-01)**
- **Counts:** 91 of 91 raw controls migrated (`64 <button>`, `24 <input>`, `3 <select>`); 0 raw controls remaining.
- **Verification:** `npm run lint` (0 warnings), `./run-tests.sh frontend` (513/513 files, 3,107 tests), `npm run sweep:quick` (113/113 checks passed), and pixel-diffed against `eae90c70` (see **Measured Before/After Visual Review** below).
- **Migrations:**
  - `completionFooterButton` (13 instances), `confirmButton` / `cancelButton` / `primaryButton` / `secondaryAction` → `Button` (`primary` / `secondary` / `danger` / `success`, `size="sm"` or `md`). *Visible:* minor (unifies heights & radii).
  - `optionsBackButton` / `backButton` / `linkButton` / `reviewToggle` → `Button` (`variant="ghost"` or `variant="link"`, `size="xs"` / `sm`). *Visible:* minimal.
  - `flowtree-surface-btn` / `lineageBtn` / mode toggles → `Button` (`variant="chip"` / `primary` / `secondary`, `size="xs"`). *Visible:* minor.
  - Condition editor metric/operator `<select>` & value `<input>` → `Select` (`size="sm"`, `bare`) and `Input` (`size="sm"`, `bare`). *Visible:* minimal.
  - Goal form date/text/number inputs and parent-inheritance checkboxes → `Input` (`size="sm"` / `md`) and `Checkbox`. *Visible:* none.

### 3. Sessions & Create Session (`pages/Sessions.jsx`, `pages/CreateSession.jsx`, `components/sessions/`, `components/createSession/`, `components/activityPicker/`) — **DONE (2026-12-01)**
- **Counts:** 39 of 39 raw controls migrated (`31 <button>`, `7 <input>`, `1 <select>`); 0 raw controls remaining.
- **Verification:** `npm run lint` (0 warnings), `./run-tests.sh frontend` (513/513 files, 3,107 tests), `npm run sweep:quick` (113/113 checks passed), and pixel-diffed against `eae90c70` (see **Measured Before/After Visual Review** below).
- **Migrations:**
  - `sessions-query-chip` (time range / sort chips) → `Button` (`variant="chip"`, `size="sm"`, `active`). *Visible:* minimal.
  - `sessions-query-picker-button`, `sessions-query-section-toggle` → `Button` (`variant="secondary"`, `size="sm"`, `fullWidth`) / `DisclosureButton`. *Visible:* minimal.
  - Activity picker search input & checkboxes → `Input` (`size="sm"`, `bare`, `type="search"`) and `Checkbox`. *Visible:* none.
  - Create Session source/template/program-day `<select>` & action buttons → `Select` (`size="md"`) and `Button` (`primary` / `secondary`). *Visible:* none.

### 4. Programs (`pages/ProgramCalendarPage.jsx`, `components/programs/`, `components/prescriptions/`, `components/modals/Program*.jsx`) — **DONE (2026-12-01)**
- **Counts:** 65 of 67 raw controls migrated (`56 <button>`, `9 <input>`); 2 native `<input type="color">` pickers intentionally kept in `ProgramBlockModal.jsx` and `ProgramBuilder.jsx`.
- **Verification:** `npm run lint` (0 warnings), `./run-tests.sh frontend` (513/513 files, 3,107 tests), `npm run sweep:quick` (113/113 checks passed), and pixel-diffed against `eae90c70` (see **Measured Before/After Visual Review** below).
- **Migrations:**
  - Calendar toolbar (`‹`, `›`, `Today`, `Select Days`, `Collapse`) → `Button` (`variant="secondary"`, `size="xs"` / `sm`) and `IconButton`. *Visible:* minor (radius/padding).
  - Bulk status bar (`Complete`, `Rest`, `Automatic`, `Cancel`, `+ Add Block`, `Plan event…`) → `Button` (`variant="secondary"`, `size="sm"`). *Visible:* none.
  - Day status menu options & "Remove from this date" → `Button` (`variant="chip"`, `size="sm"`, `active`) and `Button` (`variant="dangerOutline"` / `link`, `size="xs"`). *Visible:* minimal.
  - Plan date strip chips (`PlanOccurrenceStrip`) & block/week tabs (`PlanBucketRows`) → `Button` (`variant="chip"`, `size="xs"`, `active`). *Visible:* minimal.
  - Program/Block/Day modal inputs, checkboxes, and `<select>`s → `Input`, `Checkbox`, `Select`. *Visible:* none.

### 5. Notes (`pages/Notes.jsx`, `components/notes/`) — **DONE (2026-12-01)**
- **Counts:** 27 of 28 raw controls migrated (`21 <button>`, `5 <input>`, `1 <select>`); 1 hidden `<input type="file">` intentionally kept in `NoteAttachmentsEditor.jsx`.
- **Verification:** `npm run lint` (0 warnings), `./run-tests.sh frontend` (513/513 files, 3,107 tests), `npm run sweep:quick` (113/113 checks passed), and pixel-diffed against `eae90c70` (see **Measured Before/After Visual Review** below).
- **Migrations:**
  - Saved filter chips & category toggles → `Button` (`variant="chip"`, `size="sm"`, `active`). *Visible:* minimal.
  - Note options `···` & attachment remove icons → `IconButton` (`variant="ghost"`, `size="sm"`) / `RemoveButton`. *Visible:* none.
  - Filter condition match-mode `<select>` & keyword `<input>` → `Select` (`size="sm"`, `bare`) and `Input` (`size="sm"`, `bare`). *Visible:* none.

### 6. Analytics (`pages/Analytics.jsx`, `components/analytics/`) — **DONE (2026-12-01)**
- **Counts:** Migrated all raw `<button>`, `<input>`, and `<select>` controls to `Button`/`Input`/`Select` atoms and extracted static inline styles to CSS modules.
- **Migrations:**
  - Filter sidebar chips & measure toggles → `Button` (`variant="chip"`, `size="xs"` / `sm`, `active`). *Visible:* minimal.
  - Chart toolbar actions (expand, annotate, set goal, reset) → `Button` (`variant="secondary"` / `ghost`, `size="xs"`) & `IconButton`. *Visible:* minor.
  - `ChartNumberField`, `ActivityMetricControls`, `AnalyticsQueryConsole` inputs & `<select>`s → `Input` (`size="sm"`, `bare`) and `Select` (`size="sm"`, `bare`). *Visible:* minimal.

### 7. Activities & Templates (`pages/ManageActivities.jsx`, `pages/CreateSessionTemplate.jsx`, `components/activities/`, `components/activityBuilder/`, `components/modals/TemplateBuilderModal.jsx`) — **DONE (2026-12-01)**
- **Counts:** Migrated all non-picker raw `<button>`, `<input>`, and `<select>` controls to `Button`/`Input`/`Select` atoms (keeping native `<input type="color">` pickers) and added accessible labels to ↑/↓ buttons and color inputs.
- **Migrations:**
  - Catalogue toolbar collapse/expand & group edit/delete buttons → `Button` (`variant="secondary"`, `size="xs"`) & `IconButton`. *Visible:* minimal.
  - Builder form inputs, checkboxes, radios, and metric/group `<select>`s → `Input`, `Checkbox`, `Radio`, `Select`. *Visible:* none.

### 8. Settings, Selection & Sign-in (`components/settings/`, `pages/Selection.jsx`, `components/modals/AuthModal.jsx`, `components/layout/`) — **DONE (2026-12-01)**
- **Counts:** Migrated all non-picker raw `<button>`, `<input>`, and `<select>` controls to `Button`/`Input`/`Select` atoms and extracted static/ternary inline styles (`inlineStyle` 314 → 134).
- **Migrations:**
  - Settings inputs & `<select>`s (`GeneralSettings`, `AccountSettings`, `ReminderSettings`) → `Input` (`size="sm"`, `bare`) & `Select` (`size="sm"`, `bare`). *Visible:* none.
  - `nav-text-link` / "Forgot password?" / modal cancel/submit buttons → `Button` (`variant="link"` / `primary` / `secondary`). *Visible:* none.

### 9. Lower priority (web-only: Admin, Landing, Demo, Agent, Surface) — **DONE for Admin/Demo/Agent/Surface (2026-12-01)**
- **Counts:** Migrated Admin, Demo, Agent, and Surface raw controls too (only 3 raw `<button>` in `Landing.jsx`/`mockFullCalendar.jsx` and 11 native `<input type="color|file">` pickers remain repo-wide).

---

## Measured Before/After Visual Review (`eae90c70` → current)

Full side-by-side HTML report: [`planning/visual-review-2026-12-01/index.html`](visual-review-2026-12-01/index.html) (machine summary: [`planning/visual-review-2026-12-01/summary.json`](visual-review-2026-12-01/summary.json)).

- **Method:** Built `client/dist` at `eae90c70` (before the atom migration) in a detached git worktree and at the current working tree, captured all 28 sweep surfaces (`client/e2e/sweep/manifest.js`) at phone (`390×844 @2x`) and desktop (`1440×900 @1x`) in both light and dark themes plus all 47 overlay recipes (`surface-recipes.mjs`) against port `8012`, and pixel-diffed every pair with `pixelmatch` (`threshold: 0.1`).
- **Regressions caught on first diff pass and fixed (all re-verified at `0.000%` diff):**
  1. `ProfileWindow.module.css` — duplicate `.inlineBlock1` class added `margin-top: 12px` to `splitMenuRef`, shifting the Analytics panel down (`phone-light/analytics.png` `1.884% → 0.000%`, `desktop-light/analytics.png` `0.793% → 0.000%`).
  2. `GoalDetailModal.module.css` — 4 colliding `.inlineBlock1` definitions from `InlineActivityBuilderModal`, `GoalConvertSubView`, `GoalEditForm`, and `GoalViewMode` shifted `GoalEditForm` labels down by 8px (`goals.detail.edit.png` `4.856% → 0.000%`).
  3. `ActivityBuilder.module.css` — duplicate `.inlineBlock1` between `ActivityAssociationsField` and `ActivitySplitsSection` plus `.inlineBlock2` changing `10px` to `--font-size-2xs` (`11px`), wrapping the SMART hint to 2 lines (`activities.create-activity.png` `1.426% → 0.000%`, `activities.edit.png` `0.840% → 0.000%`).
- **Final measured results after fixes:**
  - **192 pairs compared:** **139 unchanged (`0.000%`, 0 differing pixels)**, **53 changed**, **10 after-only** (newly added recipes / surfaces that failed or did not exist on `eae90c70`).
  - **0 unintended CSS/atom regressions remain.** All 53 remaining diffs are dynamic/non-deterministic capture differences documented with per-pair reasons in `index.html`:
    - Async loading timing: `goals.detail.add-chart` (light/dark, `24.1%` — `"Loading saved views..."` in before vs loaded `"Scales: tempo against reps"` in after), `goals.detail.options` (light `2.734%` — lazy chunk frame; dark `0.000%`).
    - Non-deterministic server order: `goals.detail.activities` (`0.955%` — ungrouped activities list order).
    - Live wall-clock timestamps & freshly seeded `parity-extras` UUIDs: `sessions` (`1.230%`/`1.194%` desktop, `0.043%` phone), `goals.detail.complete` (`0.589%`), `quick-session-modal` (`0.246%`), `logs` (`0.115%`–`0.089%`), `notes` (`0.018%`–`0.011%`), `create-session*` (`0.005%`).
    - Background ReactFlow `fitView` animation frame behind canvas/modals: `goals` (`1.653%` phone light, `0.053%` phone dark), `demo-goals` (`0.856%`), `settings-*` (`0.173%`–`0.016%`, modal content itself is `0.000%` diff), `landing` (`0.178%`), `goals.detail*` (`0.187%`–`0.007%`).
    - Subpixel anti-aliasing / caret blink: `programs.day-edit`, `programs.period-create`, `analytics.sidebar`, `notes.create-filter` (`≤ 0.002%`).
