#!/usr/bin/env node
/**
 * Writes the cases the iPhone app's ports are checked against, worked out by the web's own helpers:
 *
 *   tests/fixtures/prescription_cases.json          (src/utils/prescriptionModel.js)
 *   tests/fixtures/goal_condition_series_cases.json (src/utils/goalConditionSeries.js)
 *   tests/fixtures/goal_timeline_entry_cases.json   (normalizeTimelineEntry in goalTimelineViewModel.js)
 *   tests/fixtures/program_duplication_cases.json   (src/utils/programDuplication.js)
 *
 * The helpers import without file extensions, so bundle first (packages stay external; the API client
 * is stubbed for duplication); from client/, after changing them:
 *
 *   npx esbuild scripts/export-shared-model-cases.mjs --bundle --platform=node --format=esm --packages=external \
 *     '--define:import.meta.env={"VITE_API_URL":""}' | node --input-type=module
 */
import { writeFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { evaluatePlannedMetric, getPlannedValue } from '../src/utils/sessionPrescription.js';
import {
    normalizePrescription,
    summarizePrescription,
    withAddedSet,
    withFlatValue,
    withPrescriptionNotes,
    withRemovedSet,
    withSetValue,
} from '../src/utils/prescriptionModel.js';
import { buildConditionSeries } from '../src/utils/goalConditionSeries.js';
import { normalizeTimelineEntry } from '../src/components/goalDetail/goalTimelineViewModel.js';
import { fractalApi } from '../src/utils/api.js';
import { duplicateProgramStructure } from '../src/utils/programDuplication.js';

// Run from client/.
const root = resolve(process.cwd(), '..');
const write = (name, value) => writeFileSync(resolve(root, 'tests/fixtures', name), `${JSON.stringify(value, null, 2)}\n`);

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
const summaries = [
    null,
    { schema: 1, sets: [{ metrics: [] }, { metrics: [] }, { metrics: [] }] },
    { schema: 1, metrics: [{ metric_id: 'm', split_id: null, value: 1 }, { metric_id: 'n', split_id: null, value: 2 }], notes: 'n' },
    { schema: 1, sets: [{ metrics: [], notes: 'one' }], tags: ['t'] },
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
write('prescription_cases.json', { steps: prescription, summaries, planned, evaluations });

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

console.log('Wrote prescription, goal condition series, goal timeline entry and program duplication cases.');
