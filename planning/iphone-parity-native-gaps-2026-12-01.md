# iPhone Parity — Native Gaps Hand-off (2026-12-01)

Generated from running 14 new overlay recipes (added to `tests/fixtures/surface_recipes.json`, total 33 → 47) on mobile web (`127.0.0.1:8012`) vs the iPhone app (`iPhone 16e`, 390×844, light theme, `RECIPES_DUMP=1`) via `surface-capture.sh` and `surface-diff.mjs`.

Grouped by screen in W4 order. One line per finding: surface/recipe, what is wrong in the app, and the web reference (`file:line`).

## 1. Session Detail
- `session.side-pane`: sheet width is `+3.7pt` wider than mobile web (`394pt` vs `390pt`) — `client/src/components/sessionDetail/SessionDetailPaneLayout.jsx:31`
- `session.side-pane`: session title renders as plain text instead of a heading (`Daily practice`), missing `Completed` button (app labels it `Mark session incomplete`), missing `Adjust scope` button, and goal buttons omit the `Scope activities to ` accessible prefix — `client/src/components/sessionDetail/SessionSidePane.jsx:75`
- `session.options`: tapping `Options` inside the Details sheet timed out waiting 5s for a modal — `SessionOptionsModal` either lacks `.paritySurface("modal")` or fails to present over the open Details sheet — `client/src/components/sessionDetail/SessionOptionsModal.jsx:44`
- `session.activity-menu`: tapping `Scale practice options` timed out waiting 5s for a dropdown — activity options menu lacks `.paritySurface("dropdown")` (likely using system `Menu` instead of `.fgDropdown`) — `client/src/components/sessionDetail/SessionActivityItemView.jsx:294`
- `session.time-adjust`: tapping `Adjust start time` reveals `Relative start adjustment` inline without `.paritySurface("dropdown")`, so the recipe driver cannot measure it as a dropdown — `client/src/components/sessionDetail/useRelativeTimeAdjustment.jsx:95`

## 2. Goals and Goal Detail
- `goals.detail.add-child`: modal presents full-height (`x -12, y -213, width +24, height +459`) instead of matching the compact centered card (`366×282` at `12,269`) — `client/src/components/modals/GoalModal.jsx:186`
- `goals.detail.add-chart`: tapping `+ Add chart` timed out waiting 5s for a dropdown — `AddGoalChartMenu` lacks `.paritySurface("dropdown")` (likely using system `Menu` instead of `.fgDropdown`) — `client/src/components/goalCharts/AddGoalChartMenu.jsx:52`
- `goals.detail.complete`: completion note text field has an empty accessible name (web: `Goal completion note (optional)`) and `Attach pictures, video or audio` button is missing — `client/src/components/goals/GoalCompletionModal.jsx:1`
- `goals.detail.activities`: `GoalActivitiesView` inside the modal is missing exposed header/tab/picker/footer parts inside `.paritySurface` (`Close`, tabs, `Search activities`, activity rows, `+ Create New Activity Definition`, `+ Copy Existing Activity Definition`, `+ Create New Group`, `Cancel`, `Clear`, `Add Selected`) — `client/src/components/goalDetail/ActivityAssociator.jsx:590`
- `goals.detail.move`: `Search eligible parents` field is offset (`+10,+3.4,-20,-21`) and `Close` / `Back` buttons are shifted (`+6,+6.3,-12,-12` / `0,+2.1,-1.4,-8`) — `client/src/components/goals/GoalOptionsView.jsx:382`
- `goals.detail.delete`: `Close` and `Back` buttons are shifted (`+6,+6.3,-12,-12` / `0,+2.1,-1.4,-8`) and extra headings (`Learn Blue Bossa`, `Delete Goal`) appear compared to web — `client/src/components/goals/GoalDeleteConfirmSubView.jsx:1`

## 3. Programs
- `programs.day-edit`: `Program Days` sidebar sheet is missing the pinned `New program day` footer button (`Tap(button: "New program day")` timed out after 10s) — `client/src/components/programs/days/ProgramDaysNavigator.jsx:82`
- `programs.period-create`: modal height is `-192.3pt` shorter (`y +96.2`), heading says `Plan an event` instead of `Plan event`, submit button says `Save` instead of `Add event`, and `Kind` picker / `Protect streaks` toggle widths differ (`-209.7pt` / `-268pt`) — `client/src/components/programs/CalendarPeriodModal.jsx:1`
- `programs.goals`: tapping `Program Goals` inside `Program Options` timed out waiting 5s for a sheet — `ProgramGoalsSheet` either lacks `.paritySurface("sheet")` or presents as a modal instead of a bottom sheet — `client/src/components/programs/ProgramMobileSidePane.jsx:76`
- `programs.other-programs`: missing `Active Program` group heading, program row dates format as raw ISO (`2026-11-17 – 2027-01-12`) instead of `Nov 17, 2026 - Jan 12, 2027`, and filter buttons (`All`, `Active`, `Upcoming`, `Completed`) sit `+20.2pt` lower — `client/src/components/programs/ProgramOptionsModal.jsx:31`

## 4. Analytics
- `analytics.add-to-goals`: `SavedAnalyticsSheet` is missing the `Edit goal associations` button to open the `AddViewToGoalsModal` equivalent (`Tap(button: "Edit goal associations")` timed out after 10s in both light and dark) — `client/src/components/analytics/SavedAnalyticsPreview.jsx:75`

## 5. Activities
- `activities.associate-goals`: `ActivityBuilderSheet` is missing the `Select Goals` button to open the `ActivityAssociationModal` equivalent (`Tap(button: "Select Goals")` timed out after 10s in both light and dark) — `client/src/components/activityBuilder/ActivityAssociationsField.jsx:42`
