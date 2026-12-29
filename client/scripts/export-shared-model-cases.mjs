#!/usr/bin/env node
/**
 * Writes the cases the iPhone app's ports are checked against, worked out by the web's own helpers:
 *
 *   tests/fixtures/prescription_cases.json          (src/utils/prescriptionModel.js)
 *   tests/fixtures/logged_session_plan_cases.json   (src/utils/loggedSessionPlan.js)
 *   tests/fixtures/goal_condition_series_cases.json (src/utils/goalConditionSeries.js)
 *   tests/fixtures/goal_timeline_entry_cases.json   (normalizeTimelineEntry in goalTimelineViewModel.js)
 *   tests/fixtures/program_duplication_cases.json   (src/utils/programDuplication.js)
 *   tests/fixtures/create_session_cases.json        (createSessionPayload.js, createSessionQuickDraft.js, quickSessionSummary.js)
 *   tests/fixtures/analytics_filter_cases.json      (components/analytics/analyticsGlobalFilters.js)
 *   tests/fixtures/goal_activity_sources_cases.json (src/utils/goalActivitySources.js)
 *   tests/fixtures/flow_tree_time_stats_cases.json  (components/flowTree/flowTreeTimeStats.js)
 *
 * The helpers import without file extensions, so bundle first (packages stay external; the API client
 * is stubbed for duplication); from client/, after changing them:
 *
 *   npx esbuild scripts/export-shared-model-cases.mjs --bundle --platform=node --format=esm --packages=external \
 *     '--define:import.meta.env={"VITE_API_URL":""}' | node --input-type=module
 *
 * With FIXTURE_CHECK=1 it writes nothing and fails if a committed file is stale (`npm run check:fixtures`).
 */
import { resolve } from 'node:path';

import { checking, writeFixture } from './lib/fixtureWriter.mjs';

import { evaluatePlannedMetric, getPlannedValue } from '../src/utils/sessionPrescription.js';
import {
    formatPlannedDuration,
    getPrescriptionColumns,
    normalizeCircuitPrescription,
    normalizePrescription,
    summarizePrescription,
    withAddedRound,
    withAddedSet,
    withCircuitDuration,
    withCircuitRoundValue,
    withFlatValue,
    withPlannedDuration,
    withPrescriptionNotes,
    withRemovedRound,
    withRemovedSet,
    withSetValue,
} from '../src/utils/prescriptionModel.js';
import {
    activityIdOf, loggedActivityValue, loggedCircuitRounds, loggedCircuitSlots, sessionSectionItems,
} from '../src/utils/loggedSessionPlan.js';
import { buildConditionSeries } from '../src/utils/goalConditionSeries.js';
import { normalizeTimelineEntry } from '../src/components/goalDetail/goalTimelineViewModel.js';
import { fractalApi } from '../src/utils/api.js';
import { duplicateProgramStructure } from '../src/utils/programDuplication.js';
import { buildTemplateSessionPayload } from '../src/utils/createSessionPayload.js';
import { buildQuickSessionPayload, recordedValues } from '../src/utils/createSessionQuickDraft.js';
import { distinctQuickSessions } from '../src/utils/quickSessionSummary.js';
import { inheritedCaption, isDirectLink, oneOffCaption } from '../src/utils/goalActivitySources.js';
import {
    edgeStatsLines, formatActivityDuration, formatLastActivity, formatShare, showsShareLabel, siblingShares,
} from '../src/components/flowTree/flowTreeTimeStats.js';
import { instanceMatchesScope, resolveAnalyticsGlobalFilters, sessionMatchesScope } from '../src/components/analytics/analyticsGlobalFilters.js';

// Run from client/.
const root = resolve(process.cwd(), '..');
const write = (name, value) => writeFixture(root, name, value);

// Prescriptions: each step's result, from an empty plan up.
const prescription = [];
const step = (name, input, run) => prescription.push({ name, input, op: name.split(':')[0], output: run(input) ?? null });
step('normalize:empty', { schema: 1, notes: '  ', tags: [], sets: [] }, normalizePrescription);
step('normalize:dedupes tags and trims notes', { notes: ' slow ', tags: ['a', 'a', '', 'b'], metrics: [{ metric_id: 'm', split_id: null, value: 5 }] }, normalizePrescription);
step('withSetValue:third set pads the first two', null, (input) => withSetValue(input, 2, 'm', null, 8));
step('withSetValue:blank removes', { schema: 1, sets: [{ metrics: [{ metric_id: 'm', split_id: null, value: 8 }], notes: null }] },
    (input) => withSetValue(input, 0, 'm', null, ''));
step('withFlatValue:split', null, (input) => withFlatValue(input, 'm', 's1', 12.5));
step('withAddedSet:repeats the last', { schema: 1, sets: [{ metrics: [{ metric_id: 'm', split_id: null, value: 3 }], notes: 'x' }] }, withAddedSet);
step('withRemovedSet:first', { schema: 1, sets: [{ metrics: [], notes: 'a' }, { metrics: [{ metric_id: 'm', split_id: null, value: 1 }], notes: null }] },
    (input) => withRemovedSet(input, 0));
step('withNotes:notes', null, (input) => withPrescriptionNotes(input, 'Keep it light'));
step('normalize:a duration alone is a plan', { schema: 1, duration_seconds: 1800 }, normalizePrescription);
step('normalize:drops a duration out of range', { schema: 1, notes: 'n', duration_seconds: 0 }, normalizePrescription);
step('withDuration:keeps the sets', { schema: 1, sets: [{ metrics: [], notes: null }] }, (input) => withPlannedDuration(input, 5400));
// A circuit's rounds hold `slots`: what the server stores and every platform reads.
const plannedRound = {
    slots: [{ slot_id: 's', metrics: [{ metric_id: 'm', split_id: null, value: 3 }], tags: ['t'] }], notes: 'x', tags: ['r'],
};
step('normalizeCircuit:drops empty slots', { schema: 1, rounds: [{ slots: [{ slot_id: 's', metrics: [] }], notes: ' ' }] }, normalizeCircuitPrescription);
step('withCircuitRoundValue:first value', { schema: 1, rounds: [{ slots: [], notes: null }] },
    (input) => withCircuitRoundValue(input, 0, 's', 'm', null, 8));
step('withCircuitRoundValue:keeps the slot tags', { schema: 1, rounds: [plannedRound] },
    (input) => withCircuitRoundValue(input, 0, 's', 'm', null, 8));
step('withAddedRound:repeats values, not tags or notes', { schema: 1, rounds: [plannedRound] }, withAddedRound);
step('withAddedRound:first', null, withAddedRound);
step('withRemovedRound:first', { schema: 1, duration_seconds: 600, rounds: [plannedRound] }, (input) => withRemovedRound(input, 0));
step('withCircuitDuration:keeps the rounds', { schema: 1, rounds: [plannedRound] }, (input) => withCircuitDuration(input, 5400));
const durations = [0, 45, 60, 1800, 1847, 5400, 86400].map((seconds) => ({ seconds, output: formatPlannedDuration(seconds) }));
const summaries = [
    null,
    { schema: 1, sets: [{ metrics: [] }, { metrics: [] }, { metrics: [] }] },
    { schema: 1, metrics: [{ metric_id: 'm', split_id: null, value: 1 }, { metric_id: 'n', split_id: null, value: 2 }], notes: 'n' },
    { schema: 1, sets: [{ metrics: [], notes: 'one' }], tags: ['t'] },
    { schema: 1, duration_seconds: 1800, sets: [{ metrics: [] }] },
    { schema: 1, duration_seconds: 5400, rounds: [plannedRound, plannedRound] },
].map((input) => ({ input, output: summarizePrescription(input) }));
const plan = { schema: 1, sets: [{ metrics: [{ metric_id: 'm', split_id: null, value: 10 }] }], metrics: [{ metric_id: 'f', split_id: null, value: 4 }] };
const planned = [
    { metricId: 'm', setIndex: 0, output: getPlannedValue(plan, 'm', { setIndex: 0 }) ?? null },
    { metricId: 'm', setIndex: 1, output: getPlannedValue(plan, 'm', { setIndex: 1 }) ?? null },
    { metricId: 'f', setIndex: null, output: getPlannedValue(plan, 'f') ?? null },
];
const evaluations = [
    [10, '12', true], [10, 9, true], [10, 9, false], [10, '', true], [10, null, null],
].map(([plannedValue, actual, higherIsBetter]) => ({
    planned: plannedValue, actual, higher_is_better: higherIsBetter,
    output: evaluatePlannedMetric({ planned: plannedValue, actual, higherIsBetter }),
}));
const reps = { id: 'reps', name: 'Reps' };
const weight = { id: 'weight', name: 'Weight' };
const columns = [
    { metric_definitions: [weight, reps, { id: 'old', name: 'Old', is_active: false }], split_definitions: [] },
    { has_splits: true, metric_definitions: [weight, reps], split_definitions: [{ id: 'r', name: 'Right', order: 1 }, { id: 'l', name: 'Left', order: 0 }] },
    { has_splits: false, metric_definitions: [weight], split_definitions: [{ id: 'l', name: 'Left', order: 0 }] },
].map((definition) => ({
    definition,
    output: getPrescriptionColumns(definition).map(({ metric, split }) => ({
        metric_id: metric.id, split_id: split?.id ?? null, label: split ? `${split.name} ${metric.name}` : metric.name,
    })),
}));
write('prescription_cases.json', { steps: prescription, durations, summaries, planned, evaluations, columns });

// A logged session as the Days tab's completed-session card shows it.
const loggedSections = [
    { name: 'Main', items: [
        { type: 'activity', activity: {
            activity_definition_id: 'press', name: 'Press', tags: [{ id: 'heavy' }], notes: 'felt good', duration_seconds: 1500, metrics: [],
            sets: [{ metrics: [{ metric_id: 'weight', split_id: 'l', value: 100 }], notes: 'top', tags: [{ id: 'top' }], inherited_tags: [{ id: 'heavy' }] },
                { metrics: [], notes: null }],
        } },
        { type: 'activity', activity: { activity_id: 'run', name: 'Run', metrics: [{ metric_id: 'km', split_id: null, value: 5 }], sets: [] } },
        { type: 'activity', activity: { activity_id: 'rest', name: 'Rest', duration_seconds: 0 } },
        { type: 'circuit', circuit: {
            id: 'c', name: 'Finisher', duration_seconds: 900,
            slots: [{ id: 'b', sort_order: 1, activity_definition_id: 'pull', activity_name: 'Pull' },
                { id: 'a', sort_order: 0, activity_definition_id: 'press', activity_name: 'Press' }],
            rounds: [
                { round_number: 2, members: [{ circuit_run_slot_id: 'b', metrics: [{ metric_id: 'reps', split_id: null, value: 9 }] }] },
                { round_number: 1, tags: [{ id: 'row', definition_id: 'fast' }],
                    members: [{ circuit_run_slot_id: 'a', metrics: [{ metric_id: 'reps', split_id: null, value: 8 }] }] },
            ],
        } },
        { type: 'circuit', circuit: { id: 'd', name: 'Skipped', slots: [], rounds: [] } },
    ] },
    { name: 'Older', exercises: [{ activity_id: 'run', name: 'Run', duration_seconds: 600 }] },
    { name: 'Empty' },
];
write('logged_session_plan_cases.json', {
    session: { attributes: { session_data: { sections: loggedSections } } },
    sections: loggedSections.map((section) => ({
        name: section.name,
        items: sessionSectionItems(section).map((item) => {
            if (item.type === 'activity') {
                return {
                    type: 'activity', activity_definition_id: activityIdOf(item.activity), name: item.activity.name,
                    prescription: normalizePrescription(loggedActivityValue(item.activity)) ?? null,
                };
            }
            const slots = loggedCircuitSlots(item.circuit);
            return {
                type: 'circuit', name: item.circuit.name,
                slots: slots.map(({ id, activity_definition_id: activityId, definition }) => ({ id, activity_definition_id: activityId, name: definition.name })),
                prescription: normalizeCircuitPrescription({
                    rounds: loggedCircuitRounds(item.circuit, slots), duration_seconds: item.circuit.duration_seconds,
                }) ?? null,
            };
        }),
    })),
});

// Goal condition series.
const set = (values, extra = {}) => ({
    ...extra,
    metrics: Object.entries(values).flatMap(([metricId, value]) => (
        Array.isArray(value) ? value.map((side) => ({ metric_id: metricId, value: side })) : [{ metric_id: metricId, value }]
    )),
});
const activity = {
    metric_definitions: [{ id: 'weight', name: 'Weight', unit: 'lbs' }, { id: 'reps', name: 'Reps', unit: 'reps' }],
    yield_metric_ids: ['weight', 'reps'],
};
const instances = [
    { id: 'b', session_date: '2026-03-04T00:00:00Z', sets: [set({ weight: 100, reps: 8 }), set({ weight: 110, reps: 5 })] },
    { id: 'a', session_date: '2026-03-02T00:00:00Z', sets: [set({ weight: 95, reps: 10 })] },
    { id: 'c', session_date: '2026-03-06T00:00:00Z', sets: [set({ weight: 120, reps: 3 }), set({ weight: 0, reps: 0 }, { status: 'skipped' })] },
    { id: 'undated', sets: [set({ weight: 500 })] },
];
const conditions = [
    { name: 'no condition', condition: null },
    { name: 'sets with two rules', condition: { kind: 'single_session', measure: 'sets', rules: [
        { metric_definition_id: 'weight', operator: '>=', value: 110 }, { metric_definition_id: 'reps', operator: '>=', value: 5 }] } },
    { name: 'consistency', condition: { kind: 'consistency', measure: 'sets', required_count: 2, rules: [
        { metric_definition_id: 'weight', operator: '>=', value: 100 }] } },
    { name: 'metric single session', condition: { kind: 'single_session', measure: 'metric', metric_definition_id: 'reps', operator: '>=', target_value: 8 } },
    { name: 'metric cumulative', condition: { kind: 'cumulative', measure: 'metric', metric_definition_id: 'reps', operator: '>=', target_value: 20 } },
    { name: 'set yield top', condition: { kind: 'single_session', measure: 'set_yield', operator: '>=', target_value: 800 } },
    { name: 'set yield average', condition: { kind: 'single_session', measure: 'set_yield', set_aggregate: 'average', operator: '>=', target_value: 600 } },
];
const options = { metricsById: new Map(activity.metric_definitions.map((metric) => [metric.id, metric])), yieldMetricIds: activity.yield_metric_ids };
write('goal_condition_series_cases.json', {
    activity,
    instances,
    cases: conditions.map(({ name, condition }) => {
        const { points, series } = buildConditionSeries(condition, instances, options);
        return {
            name, condition,
            points: points.map((point) => point.instanceId),
            series: series.map(({ id, label, unit, threshold, operator, data }) => ({ id, label, unit, threshold: threshold ?? null, operator: operator ?? null, data })),
        };
    }),
});

// Timeline entries: how each event reads.
const helpers = { getGoalColor: () => '#3b82f6', getGoalSecondaryColor: () => '#1e40af', getGoalIcon: () => 'circle' };
const events = [
    { id: 'e1', type: 'activity', event_type: 'activity.completed', timestamp: '2026-05-13T11:37:00Z', title: 'Completed Handstand Practice',
        subtitle: 'Upper Body Day 2', relationship: 'self', entity_id: 'i1',
        payload: { id: 'i1', name: 'Handstand Practice', duration_seconds: 336, metrics: [] } },
    { id: 'e2', type: 'activity', event_type: 'activity.associated', timestamp: '2026-05-13T11:37:00Z',
        title: 'Associated activity: Handstand Practice', relationship: 'descendant', source_goal_name: 'HSPU Single',
        payload: { activity_name: 'Handstand Practice' } },
    { id: 'e3', type: 'activity', event_type: 'activity.disassociated', timestamp: '2026-05-13T11:37:00Z',
        title: 'Disassociated activity: Archived Practice', relationship: 'self', payload: { activity_name: 'Archived Practice' } },
    { id: 'e4', type: 'goal_lifecycle', event_type: 'goal.created', timestamp: '2026-05-13T11:37:00Z', title: 'Created goal: HSPU Single',
        relationship: 'descendant', source_goal_name: 'HSPU Single',
        payload: { goal_id: 'g2', goal_name: 'HSPU Single', level_name: 'Short Term Goal' } },
    { id: 'e5', type: 'goal_lifecycle', event_type: 'goal.completed', timestamp: '2026-05-13T11:37:00Z', title: 'Completed goal: Lean Forward',
        relationship: 'self', payload: { goal_id: 'g1', goal_name: 'Lean Forward', level_name: 'Immediate Goal' } },
    { id: 'e6', type: 'goal_lifecycle', event_type: 'goal.paused', timestamp: '2026-05-13T11:37:00Z', title: 'Paused goal: Lean Forward',
        relationship: 'self', payload: { goal_name: 'Lean Forward' } },
    { id: 'e7', type: 'goal_lifecycle', event_type: 'goal.uncompleted', timestamp: '2026-05-13T11:37:00Z', title: 'Uncompleted goal: Lean Forward',
        relationship: 'self', payload: {} },
    { id: 'e8', type: 'target', event_type: 'target.created', timestamp: '2026-05-13T11:37:00Z', title: 'Created target: 10 reps',
        relationship: 'self', payload: { name: '10 reps' } },
    { id: 'e9', type: 'target', event_type: 'target.achieved', timestamp: '2026-05-13T11:37:00Z', title: 'Achieved target: 10 reps',
        relationship: 'self', payload: {} },
    { id: 'e10', type: 'note', event_type: 'note.created', timestamp: '2026-05-13T11:37:00Z', title: 'Added a note', relationship: 'self',
        payload: { content: 'Felt strong' } },
];
write('goal_timeline_entry_cases.json', {
    cases: events.map((item) => {
        const entry = normalizeTimelineEntry(item, helpers, null);
        return {
            item,
            entry: {
                eventLabel: entry.eventLabel, title: entry.title, goalTitle: entry.goalTitle, timestamp: entry.timestamp,
                contextText: entry.contextText ?? null, duration: entry.duration ?? null,
            },
        };
    }),
});

// Program duplication: the requests that copy a program's blocks and days to a new start date.
const requests = [];
fractalApi.createBlock = async (rootId, programId, data) => { requests.push({ path: `${rootId}/programs/${programId}/blocks`, body: data }); };
fractalApi.createProgramDay = async (rootId, programId, data) => { requests.push({ path: `${rootId}/programs/${programId}/days`, body: data }); };
const source = {
    start_date: '2026-03-02',
    blocks: [{ name: 'Base', start_date: '2026-03-02', end_date: '2026-03-29T00:00:00Z', color: '#22c55e', track_weeks: 1, week_start_day: 0 },
        { name: 'Peak', start_date: '2026-03-30', end_date: null, color: null }],
    days: [
        { name: 'Heavy', day_of_week: [1, 4], repeat_every_weeks: 2, scheduled_dates: ['2026-03-10'], excluded_dates: ['2026-03-12', null],
            templates: [{ id: 't1', is_required: false }, { id: 't2', order: 5 }, { name: 'no id' }],
            activity_conditions: [{ activity_definition_id: 'a1', tag_ids: ['x'] }, { activity_definition_id: 'a2', activity_deleted: true }],
            completion_min_templates: 9, goal_ids: ['g1', 'g9'] },
        { name: 'Rest', completion_min_templates: 0 },
    ],
};
await duplicateProgramStructure({ rootId: 'root-1', programId: 'new-1', source, startDate: '2026-04-06', programGoalIds: ['g1'] });
write('program_duplication_cases.json', { source, start_date: '2026-04-06', program_goal_ids: ['g1'], requests });

// Create Session: the session a template (or a program day's template) starts, and quick sessions.
const template = {
    id: 't1', name: 'Daily practice', description: 'Warm up first', template_color: null,
    template_data: {
        template_color: '#123456', total_duration_minutes: 45,
        sections: [
            { name: 'Warm-up', duration_minutes: 10, items: [{ type: 'activity', activity_definition_id: 'a1', name: 'Scales', item_key: 'k1' },
                { type: 'circuit', circuit_definition_id: 'c1', item_key: 'k2', name: 'ignored' }] },
            { name: 'Legacy', estimated_duration_minutes: 20, activities: [{ activity_id: 'a2', name: 'Old' }, { id: 'a3' }, 'a4', { name: 'no id' }] },
            { name: 'Exercises', exercises: [{ activity: { id: 'a5' } }] },
        ],
    },
};
const programDay = {
    program_id: 'p1', program_name: 'Winter', program_color: '#ff0000', block_id: 'b1', block_name: 'Base', block_color: null,
    day_id: 'd1', day_name: 'Heavy', day_number: 3, day_date: '2026-11-30',
};
const fixed = (payload) => ({ ...payload, session_start: '2026-11-30T10:00:00.000Z' });
const quickDraft = {
    startedAt: '2026-11-30T09:00:00.000Z',
    items: [
        { activity_definition_id: 'a1', has_sets: false, value: { metrics: [{ metric_id: 'm1', value: ' 12 ' }, { metric_id: 'm2', value: '' }, { metric_id: 'm3', split_id: 's1', value: 'fast' }], notes: 'good' } },
        { activity_definition_id: 'a2', has_sets: true, value: { sets: [{ metrics: [{ metric_id: 'm1', value: 5 }], notes: null }, { metrics: [], notes: '  ' }, { metrics: [], notes: 'felt easy' }] } },
        { activity_definition_id: 'a3', has_sets: false, value: null },
    ],
};
const quickSessions = [
    { id: 'q3', activity_instances: [{ id: 'i1', activity_definition_id: 'a2' }, { id: 'i2', activity_definition_id: 'a1' }] },
    { id: 'q2', activity_instances: [{ id: 'i3', activity_definition_id: 'a1' }, { id: 'i4', activity_definition_id: 'a2' }, { id: 'i5', activity_definition_id: 'a1' }] },
    { id: 'q1', activity_instances: [{ id: 'i6', activity_definition_id: 'a3' }] },
    { id: 'q0', activity_instances: [] },
];
const recorded = [
    { metrics: [{ metric_definition_id: 'm1', value: '7' }], notes: '  ' },
    { metric_values: [{ metric_id: 'm1', value: null }] },
    { sets: [{ metrics: [{ metric_id: 'm1', value: 3 }], notes: null }, { metrics: [], notes: 'x' }], notes: 'all good' },
];
write('create_session_cases.json', {
    template,
    program_day: programDay,
    goal_ids: ['g1', 'g2'],
    template_payload: fixed(buildTemplateSessionPayload(template, null, [])),
    program_payload: fixed(buildTemplateSessionPayload(template, programDay, ['g1', 'g2'])),
    quick_draft: quickDraft,
    quick_payload: buildQuickSessionPayload(quickDraft),
    quick_sessions: quickSessions,
    distinct: distinctQuickSessions(quickSessions, 5).map((session) => session.id),
    recorded: recorded.map((instance) => ({ instance, output: recordedValues(instance) })),
});

// Analytics filters: which activities and sessions a goal, activity, tag or session filter keeps.
const analyticsGoals = [
    { id: 'root', parent_id: null }, { id: 'long', parent_id: 'root' }, { id: 'mid', parent_id: 'long' }, { id: 'other', parent_id: 'root' },
];
const analyticsGroups = [{ id: 'g1', parent_id: null, associated_goal_ids: ['mid'] }, { id: 'g2', parent_id: 'g1' }, { id: 'g3', parent_id: null }];
const analyticsActivities = [
    { id: 'a1', associated_goal_ids: ['mid'], group_id: null },
    { id: 'a2', associated_goal_ids: [], group_id: 'g2' },
    { id: 'a3', associated_goal_ids: ['root'], group_id: 'g3' },
    { id: 'a4', associated_goal_ids: ['other'], group_id: null },
];
const analyticsInstances = {
    a1: [{ id: 'i1', session_id: 's1', tags: [{ id: 't1' }] }], a2: [{ id: 'i2', session_id: 's2', tags: [{ id: 't1' }, { id: 't2' }] }],
    a3: [{ id: 'i3', session_id: 's3', tags: [] }], a4: [{ id: 'i4', session_id: 's4' }],
};
const filterCases = [
    ['nothing', {}],
    ['a goal with its descendants and inherited activities', { goals: { goalIds: ['long'] } }],
    ['a goal alone, nothing inherited', { goals: { goalIds: ['long'], includeDescendants: false, includeInheritedActivities: false } }],
    ['an activity group and its subgroups', { activities: { groupIds: ['g1'] } }],
    ['a goal narrowed to an activity', { goals: { goalIds: ['root'] }, activities: { activityIds: ['a3', 'a4'] } }],
    ['templates and program days', { sessions: { templateIds: ['t1'], programDayIds: ['d1'] } }],
];
const scopeSessions = [
    { id: 's1', template_id: 't1', program_day_id: 'd1' }, { id: 's2', template_id: 't1', program_day_id: null }, { id: 's3', template_id: 't2' },
];
const tagFilters = [{ tags: { tagIds: ['t1'], match: 'all' } }, { tags: { tagIds: ['t1'], match: 'exact' } }, { tags: { tagIds: [], match: 'exact' } }];
write('analytics_filter_cases.json', {
    goals: analyticsGoals, activity_groups: analyticsGroups, activities: analyticsActivities, activity_instances: analyticsInstances,
    resolve: filterCases.map(([name, filters]) => {
        const resolved = resolveAnalyticsGlobalFilters({
            filters, goalAnalytics: { goals: analyticsGoals }, activities: analyticsActivities, activityGroups: analyticsGroups,
            activityInstances: analyticsInstances,
        });
        return {
            name, filters,
            goal_ids: [...resolved.goalIds].sort(),
            activity_ids: resolved.activityIds ? [...resolved.activityIds].sort() : null,
            session_ids: [...resolved.sessionIds].sort(),
        };
    }),
    sessions: scopeSessions,
    session_scope: filterCases.map(([name, filters]) => ({ name, kept: scopeSessions.filter((session) => sessionMatchesScope(session, filters)).map((session) => session.id) })),
    instance_scope: tagFilters.map((filters) => ({
        filters,
        kept: Object.values(analyticsInstances).flat().filter((instance) => instanceMatchesScope(instance, {}, filters)).map((instance) => instance.id),
    })),
});

// Goal Details' wording of where an activity comes from, and which entries saving may send as links.
const hspuGroup = { kind: 'descendant_group', goal_id: 'hspu', goal_name: 'HSPU', group_id: 'push', group_name: 'Push' };
const sourceActivities = [
    { name: 'own direct link', activity: { has_direct_link: true, has_direct_association: true, sources: [{ kind: 'direct' }] } },
    { name: 'own group only', activity: { has_direct_link: false, has_direct_association: true, from_linked_group: true, sources: [{ kind: 'own_group', group_id: 'push', group_name: 'Push' }] } },
    { name: 'picked definition', activity: { id: 'new' } },
    { name: 'old payload group member', activity: { has_direct_association: true, from_linked_group: true } },
    { name: 'child group', activity: { has_direct_association: false, is_inherited: true, inherited_from_children: true, sources: [hspuGroup] } },
    { name: 'child direct and group', activity: { has_direct_association: false, inherited_from_children: true, sources: [{ kind: 'descendant', goal_id: 'hspu', goal_name: 'HSPU' }, hspuGroup] } },
    { name: 'two children', activity: { has_direct_association: false, inherited_from_children: true, sources: [{ kind: 'descendant', goal_id: 'a', goal_name: 'A' }, { kind: 'descendant', goal_id: 'b', goal_name: 'B' }] } },
    { name: 'parent', activity: { has_direct_association: false, inherited_from_parent: true, sources: [{ kind: 'parent' }] } },
    { name: 'old payload child', activity: { has_direct_association: false, inherited_from_children: true, inherited_source_goal_names: ['Older'] } },
    { name: 'one-off on goal', activity: { one_off_only: true, one_off: { instance_count: 3, last_linked_at: '2026-12-12T10:00:00Z' }, sources: [{ kind: 'one_off', goal_id: 'g' }] } },
    { name: 'one-off once', activity: { one_off_only: true, one_off: { instance_count: 1 }, sources: [{ kind: 'one_off', goal_id: 'g' }] } },
    { name: 'one-off from child', activity: { one_off_only: true, sources: [{ kind: 'one_off_descendant', goal_id: 'c', goal_name: 'HSPU Singles' }] } },
    { name: 'one-off from two children', activity: { one_off_only: true, sources: [{ kind: 'one_off_descendant', goal_id: 'c1', goal_name: 'A' }, { kind: 'one_off_descendant', goal_id: 'c2', goal_name: 'B' }] } },
];
write('goal_activity_sources_cases.json', {
    description: 'client/src/utils/goalActivitySources.js over each kind of source; dates are passed through unformatted.',
    cases: sourceActivities.map(({ name, activity }) => ({
        name,
        activity,
        is_direct_link: isDirectLink(activity),
        inherited_caption: inheritedCaption(activity),
        one_off_caption: oneOffCaption(activity),
    })),
});

// The FlowTree's time split and edge details, at a fixed "now".
const timeNow = Date.parse('2026-12-18T12:00:00Z');
const timeChildren = [['root', ['fl', 'hspu', 'idle']], ['fl', ['tuck']], ['quiet', ['a', 'b']]];
const timeStats = {
    fl: { seconds: 1620, last_activity_at: '2026-12-17T10:00:00Z' }, hspu: { seconds: 420, last_activity_at: '2026-12-15T08:00:00Z' },
    idle: { seconds: 0, last_activity_at: null }, tuck: { seconds: 1500, last_activity_at: '2026-12-17T10:00:00Z' },
};
const shares = siblingShares(new Map(timeChildren), timeStats);
write('flow_tree_time_stats_cases.json', {
    description: 'components/flowTree/flowTreeTimeStats.js; relative times are measured from `now`.',
    now: '2026-12-18T12:00:00Z',
    shares: { children: timeChildren, stats: timeStats, expected: shares },
    labels: Object.fromEntries(Object.entries(shares).map(([edgeId, share]) => [edgeId, showsShareLabel(share)])),
    share_text: [null, 0, 0.004, 0.005, 0.38, 0.794, 1].map((share) => ({ share, text: formatShare(share) })),
    durations: [0, 30, 59, 60, 2700, 3600, 8040, 90061].map((seconds) => ({ seconds, text: formatActivityDuration(seconds) })),
    last_activity: [null, '2026-12-18T08:00:00Z', '2026-12-17T08:00:00Z', '2026-12-15T08:00:00Z', '2026-12-04T13:00:00Z',
        '2026-11-20T08:00:00Z', '2026-08-01T08:00:00Z', '2025-11-20T08:00:00Z', '2023-01-01T00:00:00Z']
        .map((iso) => ({ iso, text: formatLastActivity(iso, timeNow) })),
    lines: [
        { childName: 'Front Lever', parentName: 'Calisthenics', seconds: 8040, share: 0.38, lastActivityAt: '2026-12-15T08:00:00Z', windowDays: 30 },
        { childName: 'Idle', parentName: 'Root', seconds: 0, share: null, lastActivityAt: null, windowDays: null },
    ].map((input) => ({ input, expected: edgeStatsLines(input, timeNow) })),
});

if (!checking) console.log('Wrote prescription, goal condition series, goal timeline entry, program duplication, create session, analytics filter, goal activity source and FlowTree time split cases.');
