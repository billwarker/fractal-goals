# Web Loading & Empty States Inventory (P3.2)

Per-page inventory of what the web renders while initial data is loading and when the page is empty, so the native `AppShell` (plan P3.2) can mirror one consistent pattern on top of the static grid background.

> **Grid background rule:** On the web, the root app shell (`App.css` / `.app-content`) owns the grid paper once behind `<Outlet />`. Every top-level page renders transparently on top of that static grid; pages never draw or slide their own grid.

---

## Per-Page Matrix

| Page | Loading state (text & component) | Layout while loading | Grid visible? | Empty state (text & component) |
|---|---|---|---|---|
| **Goals** (`pages/FractalGoals.jsx`) | `<LoadingState variant="page" label="Loading your goals…" />` | Centered spinner + label inside `.fractal-page-container` | Yes (static app grid) | Root goal always exists; childless tree shows root node + `+` affordance |
| **Sessions** (`pages/Sessions.jsx`) | `<LoadingState label="Loading sessions…" />` inside list column; `<PageHeader>` stays visible; filter sidebar shows `isHeatmapLoading` / `isActivityFilterLoading` inline | Header + filter toggle stay mounted; centered `LoadingState` in list region | Yes | `<EmptyState title="No sessions yet" ... />` (or `"No sessions match these filters"` with Reset action) |
| **Session Detail** (`pages/SessionDetail.jsx`) | **Outlier:** renders `<SessionDetailHeader title="Loading Session" />` with empty body skeleton (no `LoadingState`) | Header bar at top + empty content area | Yes | Empty section shows `+ Add activity` (`SessionAddActivityButton`) |
| **Programs** (`pages/ProgramCalendarPage.jsx`) | `<LoadingState label="Loading programs…" />` inside main content area (`<PageHeader>` stays visible); lazy days tab uses `<LoadingState label="Loading days…" />` | Header stays mounted; centered `LoadingState` in main region | Yes | `"No programs yet"` `<EmptyState>` with `+ Create Program` CTA |
| **Notes** (`pages/Notes.jsx`) | `<LoadingState label="Loading notes…" />` inside timeline column; `<PageHeader subtitle="…" />` stays visible | Header + Filters button stay mounted; centered `LoadingState` in timeline | Yes | `<EmptyState compact title="Notes preserve the context numbers miss" description="Complete a session, then capture what changed, what worked, and what to adjust next time." />` (or `"No notes match these filters"`) |
| **Analytics** (`pages/Analytics.jsx`) | **Outlier:** `<AnalyticsLoading />` (custom wrapper around spinner + `"Loading analytics…"`) | Full-content centered card/spinner | Yes | `"Empty Analytics View"` + category picker cards (`Goals`, `Sessions`, `Activities`) |
| **Activities** (`pages/ManageActivities.jsx`) | `<LoadingState variant="page" label="Loading activities…" />` (replaces header until loaded) | Full-page centered `LoadingState` | Yes | `<EmptyState title="No activities yet" ... />` with Create CTA |
| **Templates** (`pages/CreateSessionTemplate.jsx`) | `<LoadingState variant="page" label="Loading templates…" />` (replaces header until loaded) | Full-page centered `LoadingState` | Yes | `<EmptyState title="No session templates yet" ... />` with Create CTA |
| **Settings** (`components/modals/SettingsModal.jsx`) | Opens immediately with section list (no page-level loader); individual async tabs (`AccountSettings`, `StorageSettings`, `AgentConnectionsPanel`) show inline `<LoadingState variant="inline" />` | Modal card over static page | N/A (modal) | Per-section empty states (e.g., `"No storage providers connected"`, `"No devices"`) |
| **Create Session** (`pages/CreateSession.jsx`) | **Outlier:** `<LoadingState />` with **default/no label** (spinner only, full page) | Full-page centered spinner without label | Yes | Step 1 shows `"No templates yet"` inline with Quick Session option |

---

## Inconsistencies Found & Recommended Single Pattern

Today the web has **3 patterns** across the 10 pages:
1. **Header-first + content-region `<LoadingState label="Loading <noun>…" />`** (Sessions, Programs, Notes) — the page header stays anchored on the static grid and only the data region shows a subtle centered `LoadingState` until data arrives.
2. **Full-page `<LoadingState variant="page" label="Loading <noun>…" />`** (Goals, Activities, Templates) — hides `<PageHeader>` until the query resolves, causing the header to pop in after load.
3. **Ad-hoc outliers** — `SessionDetail` (`title="Loading Session"` with blank body), `Analytics` (bespoke `AnalyticsLoading`), and `CreateSession` (`<LoadingState />` with no label).

### Recommendation (for user approval before editing)
Standardize all pages (and native `AppShell`) on **Pattern 1**:
- **Keep `<PageHeader>` mounted immediately** on the static grid (with `subtitle="…"` or blank subtitle while loading).
- **Render `<LoadingState label="Loading <noun>…" />`** inside the content region (replacing `AnalyticsLoading`, unlabeled `<LoadingState />` in `CreateSession`, and blank body in `SessionDetail`).
- **Once loaded and empty**, render `<EmptyState>` in the same content region on the static grid.
