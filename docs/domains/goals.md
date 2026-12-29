# Goals and completion conditions

Goal hierarchy, conditions, SMART, reviews, sequences, timeline, activity links and FlowTree data.

Goals form `Ultimate → Long Term → Mid Term → Short Term → Immediate` hierarchies. Fractal
roots self-scope with `root_id == id`. Goal status, contribution evidence, pause history,
association inheritance, condition evaluation, and timeline projections are service-owned.

Primary code: `services/goal_service.py` and `_goal_*` modules, `services/goal_condition_*.py`,
`blueprints/goals_api.py`, `blueprints/goal_conditions_api.py`, `client/src/components/goals/`,
and `client/src/pages/Goals.jsx`.

Goals are versioned (`row_version`), so two writes to one goal at the same moment can't overwrite each other: the
later one is refused and `@retries_write_conflicts` (`blueprints/write_conflicts.py`) runs it again on the current
rows. Put it on any new route that changes an existing goal.

## Completion conditions

Each goal completes in exactly one way (`goals.completion_condition`): an **activity threshold**
(`goal_completion_conditions` + `goal_condition_metric_rules`: single session — N sets meeting every
rule or a total yield; cumulative — a metric or yield total; consistency — N qualifying sessions,
optionally `consecutive`, where a logged miss resets the count; sets-based single-session and
consistency thresholds count "at least N sets" either as Best (each set meets every rule) or as
Average (`set_aggregate`: each rule's average across the session's counted sets); `goal_condition_tags` limits every kind
to sets carrying all chosen tags (`tag_match = 'exact'`: exactly those), instance tags included; activities without sets are one implicit set),
**children** (all child goals complete), or **manual**. Manual completion is always allowed and is
recorded as `manual_override` unless the condition is `manual`. Progress is never stored: the pure
`goal_condition_evaluator.py` runs over canonical instance evidence inside the goal's active period
(`started_at` to deadline, minus pause intervals), and `goal_condition_service.reconcile_goal`
completes or reverts goals with `completion_source == 'condition'` in the writing transaction.
After a manual uncompletion only newer evidence re-completes a goal. Rule values are
`Numeric(14,4)`. `client/src/utils/goalConditions.js` mirrors server validation and wording;
`goalConditionText.js` words it (never "sets" for set-free activities); Goal Details shows that sentence
under the description (`ConditionSentence`, the threshold builder's box in the goal's colour).
Any write that completes or reverts a goal by its condition returns `goal_changes: {completed, uncompleted}`
(`blueprints/goal_changes.py`, an `after_request` hook; never on a stored idempotent replay); the client's
axios response hook publishes it, so `GoalChangeAnnouncer` toasts it wherever the change was made, a
change synced later from the outbox included, with **Write note** for a completion. A completed goal
without a completion note shows a dismissible prompt in Goal Details; dismissing stamps
`goals.completion_note_dismissed_at`, and a later completion asks again. `CompletionConditionEditor`
(with a debounced `condition/preview` of the unsaved draft) and `CompletionConditionSummary` render it, and `ConditionProgressChart`
charts a threshold's sessions (goal details' chart, the Progress pane's Goal progress), under the
`goalCondition` query-key root.
Targets were converted by migration `e1a2c3d4f5b6` (report: `scripts/migrate_targets_to_conditions.py`)
and their tables and columns dropped by `a4b5c6d7e8f9`. The conversion's completion backfill uses
revision-local SQL evidence in `migrations/condition_backfill.py`, feeding the condition evaluator
without hydrating current ORM models. Populated historical upgrades have their own integration gate.
See [Goal conditions plan](../../planning/goal-conditions-hierarchy-creation-sequencing.md).

## SMART and reviews

SMART's S is **Specific**: a description, or an activity threshold, whose sentence stands in as the
description (`calculate_smart_status`, mirrored in `smartHelpers.js`).
SMART's R is **Reviewed** (relevance statements were retired into goal notes by `c6d7e8f9a0b1`).
Reviewed levels (`goal_levels.uses_reviews`; Ultimate, Long and Mid Term by default) review goals on a
cadence: the goal's own (`goals.review_cadence_*`) or the level's. `services/goal_review_rules.py`
schedules the next review one cadence after the latest `goal_review` note (or the start), honouring
`review_disabled` and `review_deferred_until`, and `is_reviewed` makes R depend on it: a due review
takes R away until one is written. Goals on those levels serialize a `review` object, with review dates
batch-loaded by `load_fractal_goals_for_serialization`. Notes carry an explicit
`note_kind` (`goal_completion | goal_review`, CHECK-constrained); guided reviews keep their answers in
`review_data`.

**Missed deadlines** (every level): from the day after its deadline, an open, unpaused goal shows "Deadline missed"
until it's completed, its deadline moves, or a review is written after the deadline (`isDeadlineMissed` in
`goalReview.js` and `GoalReview.swift`, both checked against `tests/fixtures/goal_missed_deadline_cases.json`). It takes
the place of "Review due"; one review settles both, and asks whether to keep the deadline, move it or add child goals.
Goals serialize `last_reviewed_at` for this. Writing or deleting a review touches its goal, so the sync feed re-sends it.

New goals start their due date at the
level's default horizon.

## Creating, due dates and sequences

Goals are created from the Program calendar, Days and Session Detail hierarchies by scoping a goal
through its icon and using its "+" (`GoalHierarchyList`, `onStartSubGoalCreation`), or from the
FlowTree via `GoalDetailModal`'s 4-step sequential flow (`GoalCreateFlow`, `GoalCreateStepper`,
`useCreateGoalDraft`: Details + level, Activities via `ActivityAssociator` with optional parent-activity
filter, Completion scoped to linked activities, Sequence + sibling/child chaining) with a live
semi-transparent draft branch preview on the focused parent. Every create path inserts the server's
goal into cached trees and refetches goal read models through `utils/goalTreeCache.js` `applyCreatedGoal`.
`POST /<root>/goals` takes the goal with its `activity_ids`, `group_ids` and `sequence` in one transaction:
all of it saves or none does, and errors name the `field`. Clients choose the goal's `id` once per draft, so a
retry never makes a second goal. Form rules (`utils/goalCreateRules.js`, `FractalFeatures/Goals/GoalCreateRules.swift`)
run the shared `tests/fixtures/goal_create_*_cases.json` and `goal_smart_draft_cases.json`. Interaction details:
[UI behaviour contracts](../../planning/ui-contracts-reference.md#creating-goals-from-hierarchies).

Deleting a goal takes its descendants and their notes (`services/_goal_deletion.py`). Fractal roots are refused
(`root_goal_delete`): the fractal itself is deleted instead. `GET …/delete-preview` gives what would go, and each
deletion leaves a `goal_deletions` record that `POST /<root>/goal-deletions/<id>/restore` undoes within 24 hours,
bringing back exactly those rows, and the sequence if its other steps are unchanged. Retention purges the records.

Due dates are soft guidance. `services/goal_deadline_rules.py` (mirrored by
`client/src/utils/goalDeadlineRules.js`, both checked against `tests/fixtures/goal_deadline_cases.json`)
warns when a date is after the parent's, before a child's, outside the level's horizon, or outside a
program. Goal create and update responses carry `deadline_warnings`. Nothing is rejected, and children
are never rewritten. Relative due text (Program calendar Goals pane and flow tree), calendar badges and drag-to-set:
[UI behaviour contracts](../../planning/ui-contracts-reference.md#goal-due-dates-on-the-program-calendar).

Sequences (`services/goal_sequence_service.py`, `blueprints/goal_sequences_api.py`) order same-level
siblings so each begins when the one before completes. They are built on pause: later steps hold a
pause interval with reason `sequence`. Manual, condition and child completions resume the next step
in their own transaction, recording `resumed_by_goal_id`, so un-completing re-pauses exactly that
step. Move, Convert Level and Delete take a goal out of its sequence. Details:
[UI behaviour contracts](../../planning/ui-contracts-reference.md#goal-sequences).

## Timeline and evidence

Goal Details has one Timeline section beneath the completion summary: a lifetime calendar heatmap (intensity =
completed-activity counts, user timezone, optional child scope) above cursor-paginated evidence
cards; selecting a date filters the list. Header, sticky calendar, footer and responsive sizing
contracts live in [UI behaviour contracts](../../planning/ui-contracts-reference.md#goal-details-and-timeline).

`blueprints/goal_history_api.py` registers history reads. `services/goal_timeline_service.py` owns the
shared evidence projection, `services/goal_activity_heatmap.py` daily aggregation, and
`services/goal_timeline_page.py` stable mode filtering/cursors. Calendar summaries use complete
evidence; pages default to 20 entries with no total-history cap, and rich activity data loads
only for the selected page. Shared activity instances count once. `components/common/CalendarHeatmap.jsx`
serves goal and session calendars; `GoalTimelineFeed.jsx` and `GoalTimelineEntries.jsx` own the list
and canonical cards. All queries share the `goalTimeline` invalidation root. Published landing
snapshots reuse the list without authenticated fetches or a heatmap.
See [Goal Timeline](../../planning/goal-activity-heatmap.md).

`goal_evidence_query.py` projects canonical timeline identities; `goal_evidence_read_model.py`
owns SQL keyset pages and timezone-aware daily aggregates. `GoalTimelineService` enriches
only the selected page through `GoalHistoryReadModel`. Snapshot publication retains its
request-scoped preloaded history projection.

`services/goal_history_read_model.py` and `services/goal_note_read_model.py` are
request-scoped bulk loaders. Analytics query caching is
bounded in development/testing and bypassed in production-like multi-worker runtimes.

Goal evidence is resolved per activity instance: active direct instance links are unioned with
existing definition/group sources, and each instance counts once across overlapping sources and
ancestor rollups. One-off links roll upward, never inherit downward or add a definition to a
reusable activity catalog. Occurrence dates retain goal lifetime and pause/completion
exclusions. `services/instance_goal_evidence.py` owns that attribution invariant;
`activity_instance_goal_service.py` owns authenticated, reversible association mutations and
reconciles affected goal conditions in the same transaction. The additive `activity_instance_goal_associations` table preserves creation history
on soft removal/restoration and cascades hard deletion. Canonical instance serialization exposes
only direct links as `associated_goal_ids`, projected with instance reads rather than per-row queries.

## Activity links and inheritance

One inheritance rule everywhere: `services/effective_goal_activities.py` is the reference (direct and group
links, live subgroups included, rolled up through every ancestor, plus one level of `inherit_parent_activities`),
and every SQL read that matches activities to goals through groups uses `services/goal_activity_scope_sql.py`
(a group link reaches its live subgroups) — timeline, heatmap, conditions, metrics, history and notes. The client
(`utils/effectiveGoalActivities.js`) and the iPhone (`GoalActivityLinks`) port it, all three checked against
`tests/fixtures/effective_goal_activities_cases.json`. Goal activity payloads carry `sources` and
`has_direct_link`; `?include=one_off` adds one-off-only entries for Goal Details ("Logged one-off"). Any change to
activities, groups or links invalidates every goal's read models (`invalidateGoalActivityReadModels`).

A goal links any number of live activity groups (migration `68b47064d279` dropped the one-group index;
its downgrade refuses while any goal holds several, listed by `scripts/report_multi_group_goals.py`).
Every goal↔group write goes through `set_goal_activity_groups` in `services/goal_activity_group_links.py`,
which records a history event per added or removed group; callers lock the root, and links are
independent (linking is idempotent, unlinking removes one group, the group-side goal list touches only
that group). Affected activity-threshold goals and ancestors are reconciled in the same transaction.
Goal payloads list groups in `attributes.associated_activity_group_ids` (`getGoalNodeActivityGroupIds`);
association relationships ignore removed link rows and deleted groups.
Goal↔group routes live in `blueprints/goal_activity_groups_api.py`.

Session Detail exposes reversible one-off links on actual activity instances (including circuit
members and completed sessions) through the scoped goal's icon, only when that instance is selected
and a goal is scoped. Cards always show the lowest goal on each branch the instance counts toward
(`InstanceGoalIcons`, the same resolution as the Goal Hierarchy pane); picking a one-off-only activity from
the scoped picker links the new instance to the scoped goal. While scoped, the
add-activity picker unions the goal's catalog with definitions linked one-off to the goal or a
descendant (`load_instance_linked_activities`, bounded, never the reusable catalog), and new
definitions are seeded with the scoped goal and its group. `useActivityInstanceGoalAssociation` owns
cache updates and evidence invalidation; duplication starts with no one-off links. Interaction details:
[UI behaviour contracts](../../planning/ui-contracts-reference.md#session-detail-one-off-goal-links) and
[Scoped goals and instance associations audit](../../planning/scoped-goals-instance-associations-audit.md) and
[Scoped-goal group prefill and one-off link visibility](../../planning/scoped-goal-group-prefill-and-instance-link-visibility.md).

## FlowTree

FlowTree time split: `GET /api/<root>/goals/time-stats` (`services/goal_time_stats.py`) returns each goal's
activity seconds in a window (or all time) and its last activity, in one bounded pass with the evidence rule;
circuit members share their run's duration. The client computes each edge's share of its siblings' time
(`flowTree/flowTreeTimeStats.js`) and shows labels and edge details
([UI contracts](../../planning/ui-contracts-reference.md#flowtree-time-split-and-edge-details)).

`flowTreeLayout.js` owns geometry. `useFlowTreeGraph` memoizes it by ordered topology,
layout mode and viewport class, separately from callbacks, colors and evidence presentation.
Optional surface widgets and the quick-session workspace load at their use boundaries.
