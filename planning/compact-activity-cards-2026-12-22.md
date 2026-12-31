# Compact activity cards on mobile web and iPhone

## Context

On phones, an activity's start, stop, duration and buttons take about 217pt per card, because full date-times
don't fit side by side and stack below 480px. Web notes touch the card's edge, and metric boxes change width
between activities. We chose direction A from the mockups: one line for the timer in every state, one shared inset,
and one metric box size. Mockups: https://claude.ai/artifact/2nPqTwCHtRFECczGbjEYQH

No API, data or sync changes.

## Current grade

| Area | Now | Why | What S+ needs |
|---|---|---|---|
| Engineering | B | Good shared primitives and a browser layout test, but the mobile CSS overrides itself across five blocks and the circuit timer repeats the markup | One timer row used by activities and circuits; replaced rules deleted |
| Usability | C | The timer pushes metrics and notes off screen | Timer in one row, 44pt targets, metrics visible without scrolling |
| Overall quality | C+ | Text on the edge, uneven boxes, an empty band at the bottom | One inset, one box size, web and iPhone matching |

## The design

**Timer row (44pt high)**

| State | Row |
|---|---|
| Not started | Target duration field, Start, instant-complete ✓ |
| Running | `19:12:06 →`, live duration, Reset icon, Complete |
| Countdown | As running, showing the remaining time; red for the last 10 seconds |
| Completed | ✓ `19:12:06 → 19:14:20`, duration, Reset icon |

- Tapping a time opens the existing relative adjustment popover ("+10m or now"), with the full date-time field above
  it. It replaces the ± buttons on phones. (Changed after review: an inline editor was hard to dismiss.)
- A time on a different day from the session's start shows a short date (`Dec 22`) before it, on a second line if needed.
- Below 390pt wide, the row drops seconds so it fits at 320. The editor always shows them.
- Errors, the countdown hint and the "another timer is running" message appear under the row.
- If an activity is completed without a start or stop time, the missing time shows as `--:--` and can be tapped to set it.

**Metric rows**: name (flexible), value box 104pt, unit 76pt, lined up on the right in single, set, split and circuit
rows. Long names and units wrap. Comparison and planned values sit under the name.

**Removing a set**: the × moves off the row's end and shows only on the selected set, in its top right corner.

**Inset**: 12pt for the header, timer, metrics, captions, notes and note box (8pt today). The empty band under the
note box goes, and so does "Track activity based on completion checkbox above."; the quick-session message stays.

## Mobile web (768px and below)

1. Add `sessionDetail/SessionTimerRow.jsx` with its own CSS module. It is presentational: state, times, duration,
   handlers and pending/disabled flags. `SessionActivityItemView.jsx` and `circuits/CircuitRunTimerControls.jsx`
   render it on phones through `useIsMobile`, and keep today's fields on desktop.
2. Open the `useRelativeTimeAdjustment` popover from the tapped time. Reuse `applyRelativeTimeAdjustment`, `validateTimerRange`,
   `localToISO` and the existing commit handlers, so drafts, errors and saves behave as they do now.
3. Circuits stay as restricted as today: times open the relative adjustment only when it is allowed now
   (not paused, no paused time, not disabled), with no typed date-time.
4. `SessionActivityItem.module.css`: set the metric columns to `minmax(0, 1fr) 104px 76px`, change the inset to
   12px, inset the notes timeline and `NoteQuickAdd` (scoped by `data-session-detail-content`), and move the ×.
   Delete the 480px stacking block and the phone timer rules it replaces.

## iPhone

1. In `SessionActivityCard.swift`, replace `timer`, `durationField`, `timerActions` and `SessionTimeField` with a
   `SessionTimerRow` that matches the web; its times open `TimeAdjustmentPanel`. `CircuitRunCard.swift` uses the same row in place
   of its own fields.
2. `MetricRowLayout`: fixed 104pt value and 76pt unit columns; remove `valueShare` and `valueMin`. Check the
   circuit card's metric rows line up with it.
3. Same inset, × placement and removed message. Notes are already inset, so they only move from 8pt to 12pt.
4. Sizes come from the web's CSS or tokens, as `apple/CLAUDE.md` requires. Same accessible names as the web.

## Web desktop

No visible change above 768px, including narrow panes: the times, ± buttons and Reset/Completed stay as they are.
The one exception is the removed "completion checkbox" message, which goes everywhere.

## Tests and docs

- Start with failing tests: a component test for the row in each state, and `client/e2e/session-detail-width.spec.js`
  updated to expect one timer row, a 104px metric box everywhere and notes 12px inside the card, at 320, 375, 390 and 768.
- Update the timer draft, lifecycle and progress tests, `CircuitRunCard.test.jsx`, and
  `e2e/activity-duration-clock.spec.js`, which clicks "Reset timer".
- Update `tests/fixtures/surface_recipes.json`, where a recipe opens "Adjust start time".
- Swift tests for the row's states and time formatting.
- Replace the mobile timer and metric text in `docs/domains/sessions.md` and `planning/ui-contracts-reference.md`.
- Run `./run-tests.sh sync-generated` and review what changed.

## Order

1. Metric columns, inset, notes and × (web, then iPhone).
2. Timer row and editor for activities (web, then iPhone).
3. Circuits on both.
4. Docs, generated files and removal of replaced code.

Likely over the 800-line PR guide, so split after step 1 if it is. Nothing is committed until you've reviewed it.

## Verification

- This worktree has no Python environment yet: run `scripts/setup-worktree.sh` first.
- `npm run test:related -- <files>`, the layout test against a fresh client build on a free port,
  `swift test --package-path apple/FractalKit`, then `./run-tests.sh changed`.
- In the running app, go through not started, running, countdown, completed and editing, for an activity with no
  metrics, one metric, sets, splits and a circuit, in light and dark, at 320, 360, 390 and 768.
- Compare web and iPhone side by side with `apple/scripts/parity-capture.sh`, and check desktop at 1280 is unchanged.
