# Programs

Program days, blocks, the calendar, dated plans and metrics.

Programs contain dated blocks and reusable program-day definitions. The complete domain and UI
description is in [Programs — domain and UI reference](../../planning/programs-domain-reference.md).
Program goal-completion totals share the Goals pane's eligibility rule: completed goals outside
inclusive program dates are excluded; unfinished goals and goals without completion dates stay
eligible, including descendants of excluded parents. Structural scope for evidence attribution
remains unchanged. Selected timeframes narrow the numerator only; the denominator remains the
program-wide eligible goal count. `services/program_goal_window.py` and
`client/src/utils/programGoalWindow.js` share regression fixtures for this contract.

`ProgramCalendarPage` owns the header Calendar/Days switcher (before Program Options) and
program date-span subtitle; `ProgramSidePane` owns scoped content and the Details/Goals
switcher beside Collapse in its header, including in the Days view.

**Ownership and scheduling.** Program days belong to the program (`program_days.program_id`), not a
block. A day recurs on weekdays (`day_of_week`) every `repeat_every_weeks` weeks (week zero is the
Monday–Sunday week containing the program start) and/or on explicit dates stored only as
`program_day_occurrence_schedules` rows. `program_day_occurrence_exclusions` suppress single dates.
Blocks only label the dates they cover (`block_for_date`) and can track weeks (`track_weeks`,
`week_start_day`); `services/program_rollups.block_weeks` and `client/src/utils/programBlockWeeks.js`
share one definition tested against `tests/fixtures/block_weeks_cases.json`. Days are managed at
`/api/<root>/programs/<program>/days[/<day>[/duplicate|/schedule|/unschedule|/move|/goals]]` and
ordered by `PUT …/days/order`. `utils/programDaySchedule.js` owns the client schedule projection.

**Calendar invariants** (every write path: UI, API, agent proposals). `services/program_calendar_invariants.py`
rejects overlapping blocks (backed by the `ex_program_blocks_no_overlap` exclusion constraint) and any
date holding more than one program day. Every calendar write takes the program row lock first.
Violations are 409 `ProgramServiceValidationError`s (`program_block_overlap`,
`program_day_date_conflict`) with a `conflicts` list; `utils/programCalendarConflicts.js` mirrors them
as editor hints. Program-day goals are bounded by the program's goals and descendants
(`services/program_focus.py`); narrowing returns 409 `program_day_goal_out_of_scope` until resent with
`prune_day_goals`. `program_block_goals` is retained legacy data.

**Evaluation.** `services/program_day_occurrences.py` is the canonical calendar evaluator (seven day
states, chain roles, per-date completion). Every caller loads candidate sessions through
`services/program_day_credits.py`, so calendar, metrics, day review, and Create Session attribute
sessions identically. Manual Complete/Rest statuses and fractal-wide calendar events
(`services/calendar_periods.py`) resolve in that evaluator: manual override, then a streak-protecting
event, then automatic evaluation. Streaks are drawn from server `chain_role`/`run_length_at_date`, never
recomputed in the client.

**Activity conditions.** A program day may also ask for activities (`program_day_activity_conditions`,
optional tags in `program_day_activity_condition_tags`, `tag_match` contains/exact), each required or
optional. One is met by any completed instance of the activity in any of the owner's sessions on the
occurrence's date (a quick session included; the session's local date, as for credits), narrowed by its
tags with the goal evaluator's `counted_sets`. `program_day_credits.load_program_activity_evidence` loads
them in one query per window. Templates and activities are one pool: every required item done, and
`completion_min_templates` (kept for API and analytics compatibility) counts both. A day may ask for
activities only; Create Session then offers "Log with a Quick Session"
(`/create-session?source=quick&activities=…`). App-only field: agent proposals don't set it.
See [Program day activities and goal completion](../../planning/program-day-activities-and-goal-completion-2026-11.md).

**Read models.** The client expects metrics calculation v10 (`services/program_metrics_service.py`,
`program_rollups.py`, `program_block_metrics.py`), day read model schema v8
(`ProgramDayReadModelService`, IANA timezone required, bounded window, cursor-paged detail), and the
root-scoped calendar feed schema v1 (`GET /api/<root_id>/programs/calendar-feed`,
`ProgramCalendarFeedService`, ≤62 days, weak ETag, month chunks nested under the day read-model query
root). `services/program_scope.py` resolves program scope; execution metrics are bounded server read
models, not client recomputation. The Days workspace reads one evaluator pass from
`GET …/plan-occurrences`. Program read models omit alignment metrics; day-review session rows
show timing and a credit-options menu without credit-source labels. Goal evidence still owns
coverage and streak evaluation.

**Dated session plans.** `program_session_plans` (`services/program_session_plans.py`) holds one plan per
program day, template, and date. Plans are virtual until saved (an unplanned occurrence *is* the
template), save with `row_version` (409 on conflict), never get rewritten by template edits (including a template overwritten from a session), and are
materialized into a session's transaction when chosen in Create Session
(`sessions.program_session_plan_id`). Create Session also lists previous days and plans; a session started
from one happens today and never credits the past date.

**UI ownership.** `pages/ProgramCalendarPage.jsx` composes the Calendar and Days views;
`components/programs/` owns the calendar, side pane, blocks panel, and `ProgramOptionsModal`;
`components/programs/days/` owns the Days workspace. Within the calendar, `ProgramCalendarView` wires
FullCalendar, `programCalendarCellDecorations.js` owns imperative day-cell decoration,
`useContinuousCalendarScroll` owns month tracking/continuous scrolling, and `useCalendarDragSelection`
owns multi-day gestures; `utils/programCalendarContinuous.js` and `utils/programCalendarStreaks.js`
own continuous-mode windows and streak drawing.

The day pane has a card for each kind of goal badge on its date (`goalsBadgedOnDate`; `ProgramDayGoals.swift`): goals
due (open), goals completed, and goal reviews in the program's lineage, with a Review button once the date has come.
A collapsed block card opens from any empty space; only its chevron closes it.

**ORM note.** `ProgramDay.template_links` is the only writable path to `program_day_templates`;
`ProgramDay.templates` is `viewonly`, so ORM cascades delete each link once.

Days logged-session cards share the Session Detail query cache. `CompletedSessionHeader` owns
badge navigation and session metadata; shared prescription editors own circuit round/member
highlighting in both editable and read-only cards. See
[Plan editor UI contracts](../../planning/ui-contracts-reference.md#plan-editors-and-planned-value-hints).

Detailed design:

- [Programs — domain and UI reference](../../planning/programs-domain-reference.md)
- [Program-level days and block weeks](../../planning/program-level-days-and-block-weeks.md)
- [Days alignment, picker, and goals](../../planning/program-days-alignment-picker-goals.md)
- [Program days and dated session plans](../../planning/program-days-session-plans.md)
- [Program calendar and chain read model](../../planning/programs-scoped-sidepane-chain-calendar.md)
- [Program metrics](../../planning/program-metrics-insights.md)
- [Program-aware session creation](../../planning/program-aware-create-session.md)
- [Manual and bulk program-day statuses](../../planning/program-day-manual-statuses.md)
- [Day review summary and session credit](../../planning/program-day-review-summary-and-credit.md)
- [Calendar events and occurrence scheduling](../../planning/program-calendar-periods-and-scheduling.md)
- [Viewport-driven calendar feed](../../planning/program-calendar-viewport-feed.md)
- [Calendar invariants and optional templates](../../planning/program-calendar-invariants-and-optional-templates.md)
