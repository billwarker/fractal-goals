# iPhone Dogfood Log (W5)

Real-device testing log for Fractal Goals on iPhone (primary target: **iPhone 12**, 390×844pt, 3×,
safe area 47pt top / 34pt bottom). Install a Debug build with `apple/scripts/device-install.sh`.

Review this log at the start of each W4 screen pass. Every confirmed bug should become a surface recipe,
UI journey, or parity backlog item so it cannot regress.

## Real-device checklist

Check these on hardware (simulators hide or soften them):
- [ ] **Safe areas & notch (390×844):** header clears the status bar, docked footers/composers clear the home indicator.
- [ ] **Keyboard avoidance:** text fields and note composers stay visible above the software keyboard and dismiss cleanly.
- [ ] **Scroll & first-load performance:** no hitching in Goals tree, Sessions list, Notes timeline, or Programs calendar.
- [ ] **Real-network sync & offline queue:** edits made offline or on flaky cellular queue, survive relaunch, and sync cleanly on reconnect.

## Issue log

| Date | Screen | Device / iOS | What happened | Severity | Guard (recipe / journey / backlog) |
|---|---|---|---|---|---|
| _YYYY-MM-DD_ | _e.g. Session Detail_ | _iPhone 12 / iOS 18.x_ | _Short factual description of what went wrong and how to reproduce._ | _P0 / P1 / P2_ | _e.g. `surface_recipes.json#...`, `JourneyTests`, or `open`_ |
| 2026-12-01 | Goal Detail | iPhone 13 Pro / iOS 26.6.1, prod, Debug | Opening the modal is slow: it stops at the bottom of the screen showing placeholder data until the goal loads. | P1 | open |
| 2026-12-01 | Goal Detail → Activities | iPhone 13 Pro / iOS 26.6.1, prod | Associate activities doesn't match the web. | P1 | `goals.detail.activities` (partly: `GoalActivitiesPicker` now embeds inline inside Goal Detail with `FGActivitySelector`, parent-inherit toggle trait, and `Cancel / Clear / Add Selected` footer; remaining: `UNGROUPED` heading trait and `Remove <activity>` button name on existing associated cards) |
| 2026-12-01 | Programs | iPhone 13 Pro / iOS 26.6.1, prod | The goal hierarchy component looks off. | P1 | `programs.goals` (fixed: `Program Options → Program Goals` opens `ProgramSidebarSheet` as a bottom sheet on the Goals tab, 0 missing/extra controls, `x 0, y -2.7`) |
| 2026-12-01 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod | While session data loads, the grid background is temporarily wrong. | P2 | open |
| 2026-12-01 | Filters (by goal) | iPhone 13 Pro / iOS 26.6.1, prod | The goal hierarchy in goal filtering looks off. | P1 | `notes.filter-goal`, `sessions.filter-goal` (partly: all 58 web controls match 1:1 with 0 web-only/native-only names; `RecipeDriver` still double-counts 4 rows scrolled above `ScrollView.minY`) |
| 2026-12-01 | All goal pickers | iPhone 13 Pro / iOS 26.6.1, prod | Goal picker modals differ from each other; the hierarchy should be one component everywhere, as Session Detail's Details pane has it. | P1 | `notes.filter-goal`, `sessions.filter-goal`, `session.adjust-scope`, `activities.associate-goals`, `ComponentGallery` `goalPicker.{filter,associate,single}` (partly: `session.adjust-scope` 9pt inset fixed to `x -0.2, y 0`, `activities.associate-goals` opens via `Select Goals` at `x 0, y 0`; `RecipeDriver` scroll double-count remains on scrollable trees) |
| 2026-12-01 | Navigation | iPhone 13 Pro / iOS 26.6.1, prod | Switching pages wipes across; the grid should stay still, with an empty state until the new page's data loads. | P1 | partly: no slide between main pages, the web's loading states on Goals, Sessions and Notes; `PerformanceTests` switch:* (0.3-0.74s, budget 0.1s) |
| 2026-12-01 | Create Session | iPhone 13 Pro / iOS 26.6.1, prod, Debug | A spinner shows for a very long time when creating a session. | P0 | open |
| 2026-12-01 | Activity picker | iPhone 13 Pro / iOS 26.6.1, prod | Activity groups aren't shown; the picker doesn't match the web. | P1 | `notes.filter-activity`, `sessions.filter-activity` (fixed: bottom-anchored card at `x 0, y -0.7`, 2-column grid, 0 missing/extra controls) |
| 2026-12-01 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod | Tapping an activity instance doesn't select or focus it. | P0 | `JourneyTests.testTapAnActivityCardToChooseIt` (fixed: the whole card takes the tap) |
| 2026-12-01 | Whole app | iPhone 13 Pro / iOS 26.6.1, prod, Debug | The app feels slow and unresponsive overall. | P0 | open |
| 2026-12-02 | Programs | iPhone 13 Pro / iOS 26.6.1, prod | Programs sidebar goal list isn't the shared hierarchy. | P1 | `programs.goals` (fixed: `ProgramSidebarSheet.goalsTab` rebuilt on `FGGoalHierarchy`; hand-built connector code removed) |
| 2026-12-02 | Sessions | iPhone 13 Pro / iOS 26.6.1, prod, Release | The grid background isn't fully drawn while the page loads, and pages still slide when switching. | P1 | partly: the app shell swaps main pages in place with no slide and draws Sessions' and Notes' grid on the whole page from the first frame; `JourneyTests` pass; to confirm on the phone |
| 2026-12-02 | Goals | iPhone 13 Pro / iOS 26.6.1, prod, Release | Completed goals' colours don't show in the tree at first; they appear a moment later. | P2 | partly: the Goals page now recomputes colours when the user's preferences or the synced levels change (it only did when goals changed); not reproduced on the large seed; to confirm on the phone |
| 2026-12-02 | Programs | iPhone 13 Pro / iOS 26.6.1, prod, Release | The Programs sidebar's goal list puts deadlines on the left; the web right-aligns them. | P2 | open |
| 2026-12-02 | Settings | iPhone 13 Pro / iOS 26.6.1, prod, Release | Switching light/dark in Settings changes the app behind it but not the open Settings modal. | P1 | fixed: modals and dropdowns follow the theme themselves (`FGModal`/`FGDropdown` covers apply `AppearanceFollower`); to confirm on the phone |
| 2026-12-02 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod, Release | The scoped goal shows a filled blue circle; the web shows a gold ring. | P2 | fixed: `FGGoalHierarchy` draws the web's ring (2pt secondary brand at 72%, 5pt out, 8pt glow), also in the goal pickers; to confirm on the phone |
| 2026-12-04 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod, Release | Adding an activity to a session in progress crashes the app. | P0 | fixed: the add-activity modal asked for `button.chip.xs`, never measured, and the spec lookup trapped (as did `.fg(.link)` in the date field's Clear and "Clear scope"); `JourneyTests.testAddAnActivityToARunningSession`, `SpecCoverageTests`, `check-native-reuse.mjs` (unmeasured `.fg`/`.fgIcon`) |
| 2026-12-04 | Header | iPhone 13 Pro / iOS 26.6.1, prod, Release | The root fractal icon doesn't switch fractals. | P0 | fixed: kept main pages have one identity per fractal; `JourneyTests.testSwitchFractalFromTheHeader` |
| 2026-12-04 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod, Release | No grid behind the session. | P1 | fixed: `.gridPaper(spacing: lg)` as `.content-container` at phone width; to confirm on the phone |
| 2026-12-04 | Selection | iPhone 13 Pro / iOS 26.6.1, prod, Release | Settings and Logout look different from the web; the Created date isn't centred. | P1 | fixed: rebuilt from `Selection.module.css` (welcome line, profile buttons, centred cards, delete ×, title size, logo shadow); a `selection` page capture still to add |
| 2026-12-04 | Selection | iPhone 13 Pro / iOS 26.6.1, prod, Release | The logo lacks the web's SMART animation, and doesn't follow the last opened fractal. | P1 | fixed: `SmartGoals` (the web's isSMART) everywhere; AnimatedGoalIcon's per-shape animations ported (checked frame by frame against the web once); the last opened fractal is one observed value (`AppModel.recentRootId`) set when a fractal's pages appear; to confirm on the phone |
| 2026-12-04 | Selection | iPhone 13 Pro / iOS 26.6.1, prod, Release | Opening a fractal wipes into Goals, and the logo changes on the way. | P2 | fixed: `swapPage` (no push animation) for cards, new fractals, the switcher and the tabs; the logo updates only once Goals is showing; to confirm on the phone |
| 2026-12-04 | Sessions → Session Detail | iPhone 13 Pro / iOS 26.6.1, prod, Release | Opening a session shows the grid in a narrow strip with bars either side, and the header changes while it loads. | P1 | fixed: Session Detail fills the width from the first frame, shows the web's "Loading Session" / "Session Not Found" (StatusState), and every page shares one header per fractal (`AppModel.header(rootId:)`), so it never resets; recorded frame by frame in the simulator |
| 2026-12-06 | Session Detail | iPhone 13 Pro / iOS 26.6.1, prod, Release | Activity inputs don't line up; hints and cascade buttons differ from the web; selecting doesn't highlight; the keyboard is hard to dismiss. | P1 | fixed: `MetricRowLayout` (the web's name 1fr / value 1.2fr / fixed unit column; the web's unit column fixed too, which also stops it covering units), hints and labels at the web's sizes, "Cascade <unit>" buttons, a field's focus selects its activity, a tap on the card outside a field or Done ends editing; checked with a split activity fixture (`parity-extras.mjs`, "Split squats") |
