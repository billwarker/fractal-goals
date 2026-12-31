# Sessions, activities and progress

Sessions, templates, tags, prescriptions, timers, circuits and progress comparison.

Sessions are the execution container. Each user can have one unfinished session per fractal,
including paused sessions.

Primary code: `services/session_*`, `services/activity_*`, `services/progress_service.py`,
`services/timer_service.py`, `blueprints/sessions_api.py`, and the matching client hooks/views.

## Templates and quick sessions

Templates have one shape (sections of items; no `session_type`, migration `aa1d1082d073` turned the old
quick templates into one-section templates). A quick session has no template: it is logged on Create
Session (source "Quick Session", `?source=quick`) as a page-only draft (`hooks/useQuickSessionComposer.js`,
`utils/createSessionQuickDraft.js`), one card of activities beside the distinct recent quick
sessions (`GET …/sessions?session_type=quick`), and created already complete by `POST …/sessions/quick-complete`
in one transaction (1–20 activities matched by position, `session_data.session_type = 'quick'`). `POST
…/sessions` refuses quick sessions (`quick_session_use_complete`). Its activities are logged in the program-day
plan's components (`prescriptions/PlanItemRow`, `PrescriptionEditor` with `valueKind="logged"`,
`PlanItemPicker`); repeating a recent one shows last time's values as the inputs' placeholders.
See [Quick sessions rework](../../planning/quick-sessions-create-session-rework-2026-11.md). Session Detail offers duplication only for completed sessions after
the shared active-session query confirms none is ongoing. Its options also save the session as a new
template or over the template it was made from (`…/session-templates/<id>/overwrite-from-session`: `expected_revision`
required; name, colour, section ids and matching `item_key`s stay). With `include_plan`,
`services/session_plan_capture.py` turns what was recorded into planned values; anything not recorded
keeps what it was planned with, and notes are never captured. Without it, an overwrite keeps the plans of
items already there. Clients send the session's queued edits first, so both need a connection. The Sessions sidebar has no completion
filter; legacy completion URL parameters do not constrain its list or heatmap.

## Activities, metrics and tags

Activity definitions and instances, metrics, sets, circuits, work intervals, templates, and tags remain relationally linked. Dynamic progress is
calculated from canonical result data; obsolete snapshot progress is not a competing source.
A tag is one `ActivityTagDefinition` per fractal, and any tag can be used on any activity: instance
links (`activity_instance_tags`), set links (`activity_set_tags`), circuit run/round scopes
(`circuit_scope_tags`, pure references) and planned tags all hold its id. Names are unique per
fractal for the tag's whole life, archived tags included, through the generated `normalized_name`
column (collapse whitespace, then trim and lowercase); `services/activity_tags.py` and
`client/src/utils/tagNames.js` mirror it against `tests/fixtures/tag_name_normalization_cases.json`.
Create and rename return 409 `tag_name_taken` with the existing tag, so pickers offer "Add" or
"Restore" and the manager offers "Merge into…" instead of ever creating a copy. Tag families
(`ActivityTagFamily`) order tags in every picker (families by `sort_order`, then "Other tags"); a
single-select family allows one of its tags directly on an instance or set (422
`tag_family_single_select`), and one on each circuit or round scope: a new scope tag replaces the
scope's sibling and any on its members, whose own tag returns on removal. The sessions page shows each
circuit tag once, at the level it was set (`utils/circuitSummaryTags.js`). Merge and
hard delete rewrite planned tags in stored plans (`services/tag_reference_rewrites.py`). Database
triggers keep each link inside its fractal and maintain `tag_signature` on instances and sets. All
pickers group options with `client/src/utils/tagPickerOptions.js`.
See [Tag families and tag-aware progress](../../planning/tag-families-and-tag-aware-progress.md).
Metric input type and precision are live settings of the shared fractal metric, including for
existing active/completed sessions and template prescriptions. Saving a metric refreshes activity
and circuit definition caches; formatting changes preserve recorded and planned numeric values.
Template session creation assembles activity-derived goal scope once after all standalone and
circuit activities are instantiated; circuits added later attach their member goals directly.

## Prescriptions

Template section items carry a stable `item_key` (never `id`, a legacy activity-id alias) and an
optional `prescription`: planned values per set or per metric, a duration for the whole activity or
circuit (`duration_seconds`), activity and set notes, and planned
tags (`tags`: catalog tag ids on the activity and on each set) (`validators/prescriptions.py`
owns shape; `services/prescriptions.py` checks that metrics and splits belong to the item's activity
and respect metric bounds, and that tags are active tags of the fractal). Planned tags are
applied to the new instance and its planned sets at session creation, like tags added in-session. Templates count content edits in
`revision`. Session creation snapshots the authoritative template's or dated plan's prescription onto
`activity_instances.prescription`, looked up by `item_key`; client-sent planned values are ignored.
Circuit items may plan rounds and per-round slot values; the run starts with the planned rounds and
snapshots the plan on `circuit_runs.prescription`.
Planned set activities start with one empty `planned` set per planned set and are reference-only
(no metric defaults). Plan editors live in `components/prescriptions/`, plan section helpers in
`services/plan_sections.py`, and the session card's "(plan …)" hint in `utils/sessionPrescription.js`. A planned duration is a
reference in the session's timer ("Plan 30m"): it never starts a countdown or completes anything.
Plans never feed completion conditions.

## Timers and durations

Timer mutations persist the timer state and derived duration statistics in one
transaction, then emit immutable event payloads after commit. Completing a session is also a
terminal timer boundary: its open ordinary activity work interval is closed in the same
transaction before the session is committed; circuit-child timing remains owned by the circuit
clock. Completing a paused session ends it at the pause boundary (`last_paused_at`), not the click:
`session_end`, paused activity timers, and paused circuit runs all close there, and any client-sent
`session_end` is ignored; `completed_at` still records the click. Timer, pause/resume, circuit
start/complete and completion writes accept `occurred_at` (the user's action time), clamped by
`services/occurred_at.py`. In-session write routes are `@idempotent` (`blueprints/idempotency.py`).
`services/timer_loading.py`
owns their response loading contract. Work-interval row locks may be reused only
inside the same SQLAlchemy transaction or savepoint.

Session Detail's "Activity" duration is live: the session's item durations plus any running activity or
circuit timer, by the one rule in `utils/sessionTime.js` (`liveInstanceSeconds`, `liveCircuitSeconds`)
that instance cards and circuit timers also use (`hooks/useLiveActivityDuration.js`). All of them tick on
one shared clock, `hooks/useSecondTicker.js`, so they change together.

## Session Detail on phones

Session Detail's main mobile workspace uses full-width hierarchy bands with depth-independent
insets, name/value/unit rows whose value box is one width everywhere, with progress hints
underneath, and one timer row (`SessionTimerRow`) shared by activities and circuits; circuit names
align left and selection perimeters paint above descendant backgrounds.
Tapping an activity's time opens the relative adjustment panel (`useRelativeTimeAdjustment`), with the full
date and time above it. A circuit's times only take the adjustments its clock allows, and are read only on the iPhone. A set is removed from its
own bottom row, once chosen.
The page's `data-session-detail-content` boundary scopes the shared component styles.
See [Mobile session hierarchy](../../planning/ui-contracts-reference.md#session-detail-mobile-hierarchy).

## Circuits and quick entry

Circuit runs follow the same selection, lifecycle, timing, removal, metric, and note contracts
as regular session activities. The parent circuit owns its clock; rounds and members remain
structural children, and circuit notes use canonical session-note targets rather than a parallel
store. Completing a quick session completes every active activity instance, including untimed ones;
quick-entry cards (Session Detail, for quick sessions started before they were created complete) have no timer or
individual completion control; Create Session logs a new one in plan rows and completes them all at once.
Quick-entry sessions remain activity-only; standard sessions and templates own the full
circuit lifecycle. Detailed behavior is covered by the circuit component and service tests.

## Progress comparison

`ProgressService` resolves predecessors for a whole batch in one SQL statement, then hydrates
only requested instances and those predecessors. An instance compares with the latest earlier
instance whose own tags match its comparison context: the same tags by default, chosen tags, or
all history (`activity_instances.progress_compare_mode` plus `activity_instance_compare_tags`),
optionally only within the same session template and/or program day
(`progress_compare_same_template` / `progress_compare_same_program_day`). It is set per instance
from the Progress pane and never changes other instances; `activity_progress_defaults` remembers the
choice per activity × template/program day, and an insert trigger pre-applies it to new instances
there. `GET …/progress-series` feeds the pane's chart: `chart_settings` (resolved by
`services/progress_chart_settings.py`) says whether it's goal progress (the in-scope goal condition,
`services/progress_chart_spec.py`), an activity trend (a metric or yield), a scatter or a metric trend,
with its metrics and set aggregation (top / average / total for yield). The choice is saved in
`activity_progress_charts` per activity × template/program day (both NULL: activity-wide, the fallback)
via `PUT …/activity-instances/<id>/progress-chart`; saved fields that no longer apply fall back to the
default (goal progress, else a scatter for 2+ tracked metrics, else a trend). Instance saves return
`progress_comparison`, and their ack writes it and the saved values to the session cache and the cached
series together (`patchProgressSeriesInstance`), so progress hints and the chart move as one. Hints show a saved value's change (▲/▼) even before completion, and the last value until one is entered. The client draws it with
the Analytics charts (`ScatterPlot`, `MetricTrendsChart`) and one set-aggregation utility,
`utils/setAggregation.js`, shared by every activity chart. Each group of sets
with the same set tags compares with the latest earlier instance in that context holding such sets,
k-th set to k-th set. Completed predecessors take priority and same-session instances are excluded.
Matching uses the trigger-maintained `tag_signature` columns (lookup keys, not stored progress).
There is no competing full-history comparison cache/calculation.
