# Native Activity Selector Contract (P5)

Audit of every web activity picker and the native rebuild contract for `FGActivitySelector` (matching `client/src/components/activityPicker/ActivityPicker.jsx`, `ActivitySelectorPanel.jsx`, `ActivityPickerModal.jsx`, and `ActivityAssociator.jsx`).

---

## 1. Web Audit — Every Caller Uses One Core Engine (`ActivityPicker`)

All 7 activity-picking flows on the web already share `client/src/components/activityPicker/ActivityPicker.jsx` (`buildActivityPickerModel` + `ActivityPickerHeader` + `ActivityPickerRows`):

| Caller | Wrapper | Presentation | Circuits toggle | Group selection ("Use Group" / "Select all") | Create / Copy | Goal scope banner |
|---|---|---|---|---|---|---|
| Notes & Sessions activity filters (`FilterPickerModals.jsx`) | `ActivityFilterModal` → `ActivityPickerModal` | Modal (`card`) | No | Yes (`Select all` / `All selected`) | No | No |
| Analytics activity filters (`AnalyticsGlobalFilterControl`, `AnalyticsChartSelectionModals`, `AnalyticsScopePane`) | `ActivityFilterModal` → `ActivityPickerModal` | Modal (`card`) | No | Multi: Yes; Single: No | No | No |
| Session Detail add-activity (`SessionSectionActivitySelector.jsx`) | `ActivitySelectorPanel` | Inline panel inside section | Yes (`Activities` / `Activity Circuits`) | Optional (`Use Group`) | Yes | Yes (`GoalScopeIndicator`) |
| Create Session quick-session & Program Day plan (`PlanItemPicker.jsx`) | `ActivitySelectorPanel` | Inline panel | Program Day: Yes; Quick Session: No | No | Yes | Yes (`GoalScopeIndicator`) |
| Template Builder (`TemplateBuilderModal.jsx`) | `ActivitySelectorPanel` | Inline panel inside modal | Yes | Yes (`Use Group`) | Yes | No |
| Circuit Builder (`CircuitBuilderModal.jsx`) | `ActivitySelectorPanel` | Inline panel inside modal | No | No | Yes | No |
| Program Day modal (`ProgramDayActivitiesField.jsx`) | `ActivityPickerModal` | Modal (`card`) | No | No | No | No |
| Goal Detail → Activities (`ActivityAssociator.jsx`) | `ActivityPicker` (embedded in Goal Detail modal) | Embedded view inside `GoalModal` | No | Yes (`Link Group` / `Linked`) | Yes (`+ Create New Activity Definition`, `+ Copy Existing Activity Definition`, `+ Create New Group`) | No |

*(Note: `ActivitySearchWidget.jsx` has zero live callers in `client/src` — only a legacy comment reference in `ActivityAssociator.jsx`. Everything live goes through `ActivityPicker`.)*

---

## 2. Core Behaviour of `FGActivitySelector`

1. **Group browsing (default when search is empty):**
   - At root (`browseGroupId == null`): show **top-level groups first** (`ActivityPickerGroupCard`, sorted by group order), then **Ungrouped** activities under the `UNGROUPED` section heading (`ungroupedLabel`).
   - Tapping a group card drills into that group (`browseGroupId = group.id`): header shows a `← Back` button (returns to parent group or root) and the group name; body shows child subgroups first, then direct activities in that group.
   - `initialBrowseGroupId` can pre-open directly inside a section's default group.
2. **Search (across all groups):**
   - Text field (`searchPlaceholder`, default `"Search activities..."`).
   - While non-empty, flattens across all groups and subgroups matching activity name/description (or circuit name/slot activities in circuits mode).
   - If `allowCreateActivity` is true and no exact match exists, offers a quick-create row from the search query.
3. **"Use Group" / whole-group selection (`allowGroupSelection`):**
   - Each group card shows a trailing action button (`groupSelectionLabel`: `"Use Group"` in Session/Template, `"Select all"` in Filters, `"Link Group"` in Goal Detail) that toggles selecting the group (or all its activities + subgroups in filter mode); selected state shows `groupSelectedLabel` (`"Selected"` / `"All selected"` / `"Linked"`).
4. **Circuits mode (`showTypeToggle`):**
   - Header leading slot renders `ViewToggleTabs` with two tabs: **`Activities`** and **`Activity Circuits`**.
   - In `Activity Circuits` mode, renders circuit definitions with subtitle `Circuit • N activity/activities` and numbered `CircuitActivityList` preview (`1. <name>`, `2. <name>`).
5. **Goal-scope indicator (`activityGoalScope`):**
   - When a goal is scoped in Session Detail's Details pane, renders `.scopeBanner` (`role="status"`) with `GoalIcon` (16pt), bold goal name, optional `Retry` button on error, and `Clear scope` button.
   - Activities linked via an instance-only link (not definition/group) display an inline `One-off link` chip (`.instanceLinkChip`).
6. **Goal Detail → `ActivityAssociator`:**
   - Top summary bar (`GoalActivitiesCounts`: `Total`, `Direct`, `Children`, `Parent`) + `ActivityPicker` embedded (`showHeader={false}`, `showFooter={false}` — footer actions register into `GoalDetailModalFooter`: `Cancel`, `Clear`, `Add Selected`).
   - Bottom actions inside picker: `+ Create New Activity Definition`, `+ Copy Existing Activity Definition`, `+ Create New Group`.

---

## 3. Accessible Names & CSS Rules

### Accessible Names
| Element | Kind | Accessible Name |
|---|---|---|
| Modal / panel title | heading | Caller `title` (`Filter By Activity`, `Select Activity Group`, `Available Activities & Groups`) |
| Close button | button | `Close` |
| Type toggle tabs (`showTypeToggle`) | tab | `Activities`, `Activity Circuits` |
| Back button (inside group) | button | `Back` / `← Back` |
| Search field | text field | `Search activities...` |
| Scope clear button | button | `Clear scope` |
| Group drill-in card | button | `<group.name>` |
| Group selection button | button | `Use Group` / `Select all` / `Link Group` (selected: `Selected` / `All selected` / `Linked`) |
| Activity row | button / checkbox | `<activity.name>` |
| Create / copy actions | button | `+ Create New Activity Definition`, `+ Copy Existing Activity Definition`, `+ Create New Group`, `Cancel Copy Mode` |
| Footer buttons (modal) | button | `Clear`, `Cancel`, `Apply` / `Apply filters` / `Add Selected` |

### Key CSS Rules (Phone `≤ 768px`)
- **`ActivityPickerModal.module.css`:** standard `Modal` card sizing (`width: 100%` within 8pt margin, max-height fitted to content up to viewport — fixes the current +341pt height overshoot on `notes.filter-activity` and `sessions.filter-activity`).
- **`ActivitySelectorPanel.module.css`:**
  - `.typeToggle`: `width: min(100%, 270pt)`, `height: 44pt` on touch (`pointer: coarse`), tab `min-height: 38pt`, `padding: 2pt`.
  - `.scopeBanner`: `min-height: 34pt`, `padding: 0 8pt`, `gap: 10pt`, `border-radius: var(--border-radius-md)` (`8pt`), `border: 1pt solid color-mix(in srgb, var(--color-brand-secondary) 62%, var(--color-border))`.
  - `.instanceLinkChip`: `margin-top: 6pt`, `padding: 2pt 6pt`, `border-radius: var(--border-radius-sm)` (`4pt`), `font-size: var(--font-size-2xs)` (`11pt`).
  - `.circuitActivityItem`: `padding: 6pt 8pt`, `column-gap: 8pt`, `border-radius: var(--border-radius-sm)` (`4pt`), `font-size: var(--font-size-2xs)` (`11pt`).
- **`ActivityPicker.module.css`:** search input `min-height: 44pt`, group cards & activity rows `min-height: 44pt`, section gap `var(--spacing-sm)` (`8pt`), card radius `var(--border-radius-md)` (`8pt`).

---

## 4. Recipes
- `notes.filter-activity`, `sessions.filter-activity` (existing)
- `goals.detail.activities` (existing — full `ActivityAssociator` contents inside `GoalModal`)
