# iPhone parity audit: what is still outstanding

Date: 2026-11-28, at commit `c323bbc5`. The checklist CI enforces is `apple/PARITY.md`, updated with this audit.

## Summary

| Screen | Status | Native today | Main gaps |
|---|---|---|---|
| Sign in | in progress | Log in, sign up, consent, forgot password, offline wording | Invite links, reset-password links, side-by-side look |
| Selection | in progress | Fractal cards, delete, header logo | New Fractal form, animated icon, side-by-side look |
| Goals | in progress | Hierarchy and tree modes, the header | View options, "+" options, adding a child from the tree, program scope, ASK AI |
| Goal Detail | in progress | Every tab, edit/create, complete, options, reviews, charts carousel | Saved goal/session Analytics charts, picker groups, description media, links into it |
| Sessions | in progress | List, cards, filters, heatmap | Goal picker connectors, query in the address, wide layouts |
| Notes | in progress | Timeline, filters, saved filters, edits | Media on the Notes page, opening goals/reviews natively, query in the address, wide layouts |
| Session Detail | in progress | Full page, side pane, circuits, every queued write | Sync indicator, quick-session workspace, plan chips, a few pickers and settings |
| Programs | in progress | Calendar, selection, day sheet, options and forms, Days view and plans | Overview metrics, Goals tab, calendar decorations, Days view extras, links into it |
| Analytics | web | — | The whole page (18 chart types, filters, saved views) |
| Create Session (+ quick) | web | — | The whole flow |
| Templates | web | — | The whole page |
| Activities | web | — | The whole page, and the activity/circuit builders other screens open |
| Settings | web | — | Opens the web's settings (appearance, time zone, cloud storage, account) |

Native screens: 8 in progress. Still the web inside the app: 5 (Analytics, Create Session, Templates,
Activities, Settings). Admin and Logs stay web only, by design.

## 1. Links that open the web although the screen is native

These are small and wrong today: a native screen exists, but `Route.page` doesn't map the link.

- `/programs/{id}`: Goal Detail's programs, the session card's program, a note's program (only
  `/programs` maps).
- `/goals?goal={id}`: a session's completed goals, a note's goal, a goal note's Edit (they open the web's
  Goals page, not native Goal Detail).
- Session Detail's goal hierarchy opens the native Goals page, not that goal's detail.

Fix: map both in `Route.page`, and give Goals a way to open with a goal selected.

## 2. Screens still the web inside the app

| Screen | Web source | What it holds | Native size estimate |
|---|---|---|---|
| Analytics | `pages/Analytics*`, `components/analytics/` | 5 activity, 7 goal and 6 session chart types, global filters, scope pane, saved views and dashboards, annotations, setting goals from charts, query console | Large: the biggest remaining screen |
| Create Session | `pages/CreateSession*` | From a template, a program day or blank; quick sessions and their activity selector | Medium |
| Templates | `pages/ManageSessionTemplates*` | Template list and builder (sections, activities, circuits, planned values) | Medium–large |
| Activities | `pages/ManageActivities.jsx` | Activity and group management, the activity builder (metrics, splits, predefined values), circuit definitions, the tag catalog | Large; other screens open its builders |
| Settings | the settings modal | Appearance, time zone, cloud storage connections, account | Small–medium |

Also embedded: "+ ADD SESSION" in the header (Create Session), Manage Session Templates and Manage
Activities on Sessions, the New Fractal form on Selection, and ASK AI.

## 3. Outstanding by native screen

### Sign in and Selection
- Invite links (`?invite_key=&email=`) and reset-password links.
- New Fractal opens the web's goal form; the SMART logo doesn't animate.
- Neither has a recorded side-by-side capture.

### Goals
- The options bar's "+" and view options (hide completed, hide or fade inactive goals), saved layouts.
- "+ Add Child Goal" under each goal, and adding from the tree (both open the web).
- Scoping the tree to a program; ASK AI.

### Goal Detail
- Saved **goal and session** Analytics views on a goal open Analytics. Views about one activity are
  native.
- Activities picker: selecting a whole group, creating a group, creating or copying an activity.
- Description media; the expanded chart; setting a goal from a chart; editing a past review.

### Sessions and Notes
- The goal picker's ancestor/descendant arrows and connector lines.
- The query kept in the page's address (the web keeps it in the URL, so it survives navigation).
- Notes page: showing and adding media attachments (Session Detail now does both); opening a goal note's
  goal and a review's form natively.
- Wide layouts (768 pt and up).

### Session Detail
- The sync indicator (pending and rejected changes and their review sheet).
- The quick-session workspace: quick sessions open as a plain session.
- Plan chips and planned values on activity cards (`ActivityPlanNote`, `PlannedValueChip`).
- Predefined metric values as a picker, editing a note, note templates.
- Goal hierarchy: "adjust scope" and sub-goal create.
- Progress: the "Specific tags" picker, chart settings (`session.instance.progress-chart`), goal lines,
  the expanded chart.
- Circuits: member tags, round notes, duplicate, editing the definition.
- Creating activity or circuit definitions (they need the native Activities builders).
- The add-activity and tag pickers use native iOS lists, not the web's sheet styling.

### Programs
- The sheet's overview metrics (adherence, streaks) and its Goals tab; focus goals.
- Calendar decorations: streaks, goal deadlines, calendar periods, date-note markers.
- Days view: reordering and duplicating days, the compare column and copying a plan across, plan item
  tags, circuit plans (rounds), executed-session detail on a plan.
- Day form: weekday and date conflicts ("Taken by …").
- Block colours use the iOS colour picker, not the web's palette.
- The forms use native iOS forms, not the web's modal styling.

## 4. Verification gaps

- **Side-by-side captures**:
  - Covered: Goals, Sessions, Notes, Goal Detail (main tabs), Session Detail (page and Details sheet),
    Programs calendar, at 390 pt light and dark and 440 pt light.
  - Not yet: dark at 440 pt; every sheet and form (Program Options and its forms, the plan editor, tag
    and goal-link pickers, the review form); Sign in and Selection.
- **No test data** for circuits, attached saved views, connected cloud storage, or program days with
  templates. Those native screens are unit-tested but haven't been seen on screen against the web.
- **Journey tests** in the plan (XCUITest against `browser_test_server.py`) aren't written: completing a
  goal, adding a child offline then reconnecting, running a session offline and reconnecting, marking a
  program day complete.
- **Fixtures** cover session and circuit ops, the tree layout, goal windows and condition validation.
  The Swift ports of these are tested only by hand-written cases:
  - `goalConditionSeries.js`
  - `prescriptionModel.js`
  - program duplication
  - `normalizeTimelineEntry`

## 5. Suggested order

1. **Links** (section 1): small, and it removes the most visible web hops.
2. **Session Detail essentials:** the sync indicator, plan chips, the quick-session workspace.
3. **Test data and captures:**
   - Seed a circuit, a template on a program day, and an attached saved view.
   - Capture every sheet and form in both themes at both sizes.
4. **Settings and Create Session:** the most-used remaining web screens.
5. **Activities** (its builders unblock the remaining "create definition" gaps), then **Templates**.
6. **Analytics:** last and largest; once it's native, Goal Detail's remaining chart gap closes too.
7. **Journey tests and the missing shared fixtures.**
