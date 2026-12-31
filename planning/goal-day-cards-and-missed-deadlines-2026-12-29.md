# Goal day cards, missed-deadline reviews and block card expansion

Status: built 2026-12-29, awaiting review. The iPhone work also fixed the shared date field's calendar, which opened as a narrow strip.

## Context

The program calendar shows goal reviews, due dates and completions, but the day's side pane only has a "Goals due" card. That card also lists completed goals under the wrong heading, and reviews don't appear at all. Separately, nothing happens when a goal passes its deadline beyond red due text. Block cards in the sidebar only open from a small chevron.

After this change, each calendar badge has a matching card for its day, a missed deadline leads into a review where the user can act on it, and block cards open from any empty space.

**Decisions made**
- The "Deadline missed" banner clears when the deadline is moved, the goal is completed, or a review is written after the deadline passed. Missing a new deadline brings it back.
- It applies to every goal level. Short Term and Immediate goals still get no scheduled reviews.

**Defaults I chose (edit if wrong)**
- A goal due today isn't missed until tomorrow, in the user's timezone.
- Paused goals (including waiting sequence steps) don't show the banner.
- If a scheduled review is also due, only "Deadline missed" shows. One review settles both.
- No new push reminder for missed deadlines.

## Current grade → S+

| Area | Now | What reaches S+ |
|---|---|---|
| Engineering | A-: shared, fixture-tested review rules | One missed-deadline rule, tested against the same cases in JavaScript and Swift |
| Usability | C+: mislabelled card, badge with no card, missed deadlines lead nowhere | Every badge has a card, and a missed deadline has a next step |
| iPhone parity | D here: the day pane has no goal cards | The same three cards, banner and review form as mobile web |

## Behaviour

**Day pane cards**, each shown only when it has goals:
- **Goals due**: open goals with this deadline, with their due text as now.
- **Goals completed**: goals completed on this date.
- **Goal reviews**: goals whose next review falls on this date.
  - Once the date arrives: a **Review** button opens the review form directly.
  - Before then: "Review on Jan 12" and no button.
  - The goal's name opens its details at any time.

**Deadline missed banner**, same style as "Review due":
> **Deadline missed**
> Due Dec 19 (4 days overdue). Review the goal and decide what's next. **[Review]**

**Review form, when opened for a missed deadline**, gains a "What's next for this goal?" section above the existing questions:
- **Move the deadline**: date field with the existing soft warnings (after parent, outside level range, and so on). The new date must be today or later.
- **Break into child goals**: saves the review, then opens the normal create-child flow, so no answers are lost. Hidden for Immediate goals and wherever a child can't be added.
- **Keep the deadline**: the default.

The review still needs a status or an answer, as now. If the deadline is moved, it's saved first and then the review, so a failed review can be retried safely without a duplicate note.

**Block cards**: when collapsed, clicking any empty space opens the card. When open, only the chevron closes it. Edit and Delete never toggle it, and neither does selecting text.

## Changes

### Server
- Add `last_reviewed_at` (timestamp or null) to every goal in `services/_serialize_goals.py` and `contracts/entities.py`. `goal.review` can't be used because it's absent on Short Term and Immediate goals.
- Reuse the date that `attach_last_review_dates` (`services/goal_review_rules.py`) already loads in bulk. Check every list path that serializes goals calls it, so this adds no per-goal query.
- Confirm a new review note re-sends its goal in the sync feed for non-review levels, or the iPhone banner won't clear.
- No migration. `note_service` already accepts reviews on any level.

### Shared rule
- `isDeadlineMissed({ deadline, completed, paused, lastReviewedOn, today })` in `client/src/utils/goalReview.js`, mirrored in `FractalDomain/GoalReview.swift`.
- New `tests/fixtures/goal_missed_deadline_cases.json`: due today, due yesterday, no deadline, completed, paused, reviewed on the deadline day, reviewed after it, and a second missed deadline.

### Web (desktop and mobile share these components)
- `utils/programCalendarGoalEvents.js`: `goalsBadgedOnDate` returns `{ due, completed, reviews }`. It currently skips review badges.
- `programs/ProgramDayPane.jsx`: replace `DueGoalsCard` with one `DayGoalsCard` (title and rows), used three times in its own file. `ProgramSidePane.jsx` passes the groups.
- `useProgramDetailController.js` and `ProgramCalendarPage.jsx`: open a goal straight to `goal-review` through the modal's existing `initialView`/`initialViewKey`.
- `goalDetail/GoalReviewBanner.jsx` and `GoalReviewSection.jsx`: the missed variant. `GoalDetailModalRenderSurface.jsx` currently renders the prompt only for reviewed levels, so lift that condition for missed deadlines.
- `goalDetail/GoalReviewForm.jsx`: the "What's next" section in its own component, `GoalMissedDeadlineChoice.jsx`. It reuses `deadlineWarnings`, `deadlineContextForGoal` and the modal's `handleAddChildGoal`. The form remembers that it was opened for a missed deadline, so the section doesn't vanish when the new date saves.
- `programs/ProgramBlocksPanel.jsx`: click handler on the collapsed card that ignores clicks on buttons, plus a pointer cursor. The chevron stays the keyboard and screen-reader control.

## By platform

**Web desktop**: cards stack in the side pane below the program day. The goal opens in the existing modal. Block cards get a hover state while collapsed.

**Web mobile (768px and below)**: the same cards in the bottom sheet. Review buttons are at least 44px tall, and the three choices stack in one column. Check 360 and 390px.

**iPhone**
- `ProgramCalendarModel.swift`: port the badge grouping, including the program's goal lineage for reviews.
- `ProgramDayPane.swift`: add the three cards. "Goals due" is also missing there today.
- `ProgramsView.swift`: the day cell's flag currently marks every deadline, completed goals included. Make it follow the same grouping as the cards.
- `Route.swift` and `GoalDetailView.swift`: a way to open a goal on a new review.
- `GoalDetailScreens.swift`: missed banner and "What's next" section. Reuse the deadline warnings and `startCreate`.
- `ProgramSidebarSheet.blockCard`: tapping the header currently also closes the card. Change it so the whole card opens and only the chevron closes.

It ships together with the web, with no new entry in `apple/parity-pending.json`.

## Order of work

1. Failing tests for the mislabelled completed goals and the missing review card, then the web day cards.
2. Block card expansion on web and iPhone.
3. Server field, shared rule and fixture.
4. Web banner and review form.
5. iPhone cards, banner and review form.
6. `docs/domains/goals.md` and `programs.md`, generated files, and this plan saved to `planning/`.

This may pass the 800-line PR guide. If so, steps 1–2 split cleanly into their own PR.

`apple/parity-pending.json` already has another session's uncommitted edit in this checkout. I'll leave that edit alone and regenerate the iPhone catalogue in a clean worktree.

## Verification

- **Backend**: `./run-tests.sh file tests/integration/test_goal_reviews_api.py`, extended for `last_reviewed_at` on a Short Term goal, its sync-feed update, deleted review notes being ignored, and query count.
- **Web unit**: `npm run test:related` for the rule, grouping, day pane, banner, form (including a failed save and retry) and blocks panel.
- **Browser**: extend `goal-reviews.spec.js`, `program-goal-due-dates.spec.js` and `program-blocks-sidepane.spec.js`, on desktop and mobile, against a fresh build and a free port.
- **iPhone**: `swift test --package-path apple/FractalKit`, the parity checks, and side-by-side captures of the day pane, banner and review form.
- **By hand in the app**: miss a deadline, then try each of the three choices. Check light and dark themes.
- **Final gate**: `./run-tests.sh changed` passes. Changes stay uncommitted for your review.
