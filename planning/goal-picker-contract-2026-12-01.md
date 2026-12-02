# Native Goal Picker Contract (P4.2)

Contract for the iPhone's unified `FGGoalPicker` (built on `FGGoalHierarchy`, generalized from `GoalHierarchyRows` in Session Detail's Details pane), matching the web's unified `GoalPickerModal` + `GoalPickerPanel` (`client/src/components/goals/GoalPicker.jsx` + `GoalPicker.module.css`).

> [!IMPORTANT]
> The inner tree is **`GoalHierarchyList`** (`variant="session"`, `density="comfortable"` on phones, `"default"` when `compactLayout` is true). Do **not** alter `GoalHierarchyRows`'s row structure, icon placement, or connector lines — `FGGoalPicker` renders the exact same tree component with a left-side control gutter (`getGoalLeftSlot`).

---

## 1. Component Name & Variants

- **Web:** `GoalPickerModal` (modal wrapper) and `GoalPickerPanel` (inline body, also used by `SessionGoalScopePanel` in Create Session).
- **Native:** `FGGoalPickerModal` (presented via `.fgModal`) and `FGGoalPickerPanel` (inline view).

| Variant | `selectionMode` | Bulk ancestor/descendant controls | Highlighting | `Clear` button | Default confirm label | Callers |
|---|---|---|---|---|---|---|
| `filter` | `multiple` | Yes (`↑` ancestors + `↓` descendants) | `connectorHighlightMode: "bulk"`, `showGoalHighlightHalo: true` | Yes | `Apply (N)` | Notes/Sessions goal filter (`FilterPickerModals`), Analytics global & scope filters |
| `associate` | `multiple` | Optional (`showAncestorControls`, default `true`; `false` on Activity/Group link) | `highlightSelectionAncestors: true`, `connectorHighlightMode: "lineage"` | Optional (`showClear`, default `true`; `false` on Activity/Group link) | `Apply (N)` (or caller-specific `Save`, `Associate N Goals`, `Save N Linked Goals`) | Programs target/focus goals, Session Detail "Adjust scope", Activity Builder associate, Group Builder link, Analytics "Show on goals", Create Session inline scope |
| `single` | `single` | No | `connectorHighlightMode: "bulk"`, `showGoalHighlightHalo: true` | Yes | `Select goal` (or `Next`) | Analytics chart goal, Analytics annotate parent goal |

---

## 2. Accessible Names (Must Match Web Exactly for `surface_recipes.json`)

| Element | Role / Kind | Accessible Name | Notes |
|---|---|---|---|
| Modal header | heading | Caller `title` | e.g. `Filter By Goal`, `Adjust Session Goal Scope`, `Associate "<Activity>"`, `Show “<view>” on goals`, `Select Target Goals`, `Link Goals: <Group>` |
| Close button | button | `Close` | Standard `Modal` header close button |
| Search field | text field | `searchPlaceholder` (`Search goals` or `Search goals...`) | `autoFocus` disabled on mobile so keyboard stays closed on open |
| Scope toggle (when `scopeLabel` set) | checkbox / toggle | `scopeControlLabel || "Scope to <scopeLabel>"` | e.g. `Scope to <program name>` or `Only goals associated with <activity>` |
| Hide completed toggle (when shown) | checkbox / toggle | `Hide completed goals` (or `Completed goals are hidden` when locked) | `initialHideCompletedGoals` per caller |
| Locked-goal legend (when `lockedGoalIds.length > 0`) | text | `* <lockedGoalLegend>` | Shown once above the tree; locked rows show `*` with `aria-label={lockedGoalLabel}` |
| Goal row selection control | checkbox (`multiple`) / radio (`single`) | `Select <goal.name>` (or `<goal.name>, <lockedGoalLabel>` if locked) | Disabled when locked or `getGoalDisabledReason(goal)` returns text |
| Ancestors bulk toggle (multi, when `showAncestorControls`) | checkbox | `Select all ancestors of <goal.name>` | Glyph `↑`; disabled when goal has no ancestors |
| Descendants bulk toggle (multi) | checkbox | `Select all descendants of <goal.name>` | Glyph `↓`; disabled when goal has no descendants |
| Goal row body | button / row | `<goal.name>` | Tapping the row toggles selection (same as the left checkbox/radio) |
| Validation / confirm error | alert | Error text | Shown below tree when `validateSelection` or async `onConfirm` fails |
| Footer hint (optional) | text | `footerHint` | Shown left-aligned in footer (full-width above buttons on phone) |
| Clear button (when `showClear`) | button | `Clear` | Clears draft selection to `[]` |
| Cancel button | button | `Cancel` | Dismisses modal without saving |
| Confirm button | button | `confirmLabel` (default `Apply (N)` / `Select goal`; `Applying…` while pending) | Disabled while pending, when `requireChange` & unchanged, or when `validateSelection` returns non-empty |

---

## 3. Sizes & Layout from `GoalPicker.module.css` (Phone `≤ 768px`)

Reference module: `client/src/components/goals/GoalPicker.module.css` (and `Modal.module.css` for `size="lg"`).

- **Modal presentation:** `Modal size="lg"` (`data-parity-surface="modal"`), `.body` has `padding: 0; display: flex; flex-direction: column; min-height: 0;` on phone so the tree fills remaining height.
- **Outer `.selector` (modal):** `gap: var(--spacing-md)` (`12pt`), `flex: 1 1 auto; min-height: 0`.
- **`.searchInput`:** `width: 100%`, `min-height: 44pt`, `padding: 0 14pt`, `border: 1pt solid var(--color-border)`, `border-radius: 6pt`, `font-size: var(--font-size-base)` (`15pt`), `background: var(--color-bg-input)`.
- **`.optionsRow`:** flex-wrap row, `gap: var(--spacing-xs) 20pt` (`4pt` vertical, `20pt` horizontal). Toggle hit height `min-height: 36pt`; checkbox box `18×18pt`, `border-radius: var(--border-radius-sm)` (`4pt`), `gap: var(--spacing-sm)` (`8pt`), `font-size: var(--font-size-sm)` (`13pt`).
- **`.treeFrame` (phone):** `flex: 1 1 auto; min-height: 0; overflow: auto;`
  - Left gutter (`padding-left`):
    - 3 controls (`filter` / `associate` with ancestors): `96pt` (`padding: 4pt 0 4pt 96pt`)
    - 2 controls (`associate` without ancestors): `66pt`
    - 1 control (`single`): `40pt`
- **`.controlRow` (phone, left slot of `GoalHierarchyList`):**
  - Control cell size: `26×26pt` (`border: 1pt solid var(--color-border)`, `border-radius: var(--border-radius-sm)` `4pt`), `gap: var(--spacing-xs)` (`4pt`), offset `10pt` left of the tree row icon.
  - Row widths: `86pt` (3 controls), `56pt` (2 controls), `26pt` (1 control).
- **`.footer` (phone):** `padding: var(--spacing-md)` (`12pt`), `gap: var(--spacing-sm)` (`8pt`), `flex-wrap: wrap`.
  - `.secondaryButton` / `.primaryButton`: `min-height: 44pt`, `padding: 0 var(--spacing-md)` (`12pt`), `border-radius: 6pt`, `font-size: var(--font-size-md)` (`14pt`), `font-weight: 600`; `flex: 1 1 0` (`.primaryButton` `flex-grow: 1.4`).

---

## 4. Specimens & Recipes
- **Gallery specimens (`client/src/gallery/specimens.jsx`):** `goal-picker.filter`, `goal-picker.associate`, `goal-picker.single`.
- **Surface recipes (`tests/fixtures/surface_recipes.json`):** `notes.filter-goal`, `sessions.filter-goal`, `activities.associate-goals`, `analytics.add-to-goals`, `session.adjust-scope`.
