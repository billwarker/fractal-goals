#!/usr/bin/env node
/**
 * Writes tests/fixtures/session_op_cases.json: in-session writes worked out by the web's own helpers
 * (src/offline/sessionOps.js), so the iPhone app's SessionOps is checked against the same requests and
 * the same patched records. The helpers import without file extensions, so bundle first; from client/,
 * after changing them:
 *
 *   npx esbuild scripts/export-session-op-cases.mjs --bundle --platform=node --format=esm | node --input-type=module
 *
 * With FIXTURE_CHECK=1 it writes nothing and fails if the committed file is stale (`npm run check:fixtures`).
 */
import { resolve } from 'node:path';

import {
    applySessionCompletion,
    applySessionPause,
    applySessionResume,
    applyTimerAction,
    buildInstanceUpdateRequest,
    instanceBase,
} from '../src/offline/sessionOps.js';
import { applyTagChange, buildPlaceholderRound, buildPlaceholderRun, cascadeMemberMetric, patchRun, placeholderCircuitInstances, removeRoundFromRun } from '../src/offline/circuitOps.js';
import { checking, writeFixture } from './lib/fixtureWriter.mjs';

// Run from client/.
const root = resolve(process.cwd(), '..');
const rootId = 'root-1';
const at = '2026-11-27T10:30:00.000Z';

const instance = (id, fields = {}) => ({
    id,
    session_id: 'session-1',
    activity_definition_id: `def-${id}`,
    name: `Activity ${id}`,
    time_start: null,
    time_stop: null,
    duration_seconds: null,
    target_duration_seconds: null,
    is_paused: false,
    last_paused_at: null,
    total_paused_seconds: 0,
    completed: false,
    sets: [],
    metrics: [],
    ...fields,
});

const session = (fields = {}, instances = []) => ({
    id: 'session-1',
    root_id: rootId,
    session_start: '2026-11-27T10:00:00.000Z',
    session_end: null,
    total_duration_seconds: null,
    is_paused: false,
    last_paused_at: null,
    total_paused_seconds: 0,
    completed: false,
    completed_at: null,
    attributes: { session_data: { sections: [] } },
    activity_instances: instances,
    ...fields,
});

const running = (id, fields = {}) => instance(id, { time_start: '2026-11-27T10:10:00.000Z', ...fields });

const timerCases = [
    { name: 'start', session: session({}, [instance('a')]), instanceId: 'a', action: 'start' },
    { name: 'start with a target, the session paused', session: session({ is_paused: true, last_paused_at: '2026-11-27T10:20:00.000Z' }, [instance('a')]),
        instanceId: 'a', action: 'start', extraData: { target_duration_seconds: 300 } },
    { name: 'start, switching from the running one', session: session({}, [running('a'), instance('b')]),
        instanceId: 'b', action: 'start', extraData: { switch: true } },
    { name: 'complete a running one', session: session({}, [running('a', { total_paused_seconds: 60 })]), instanceId: 'a', action: 'complete' },
    { name: 'complete a paused one', session: session({}, [running('a', { is_paused: true, last_paused_at: '2026-11-27T10:25:00.000Z', total_paused_seconds: 30 })]),
        instanceId: 'a', action: 'complete' },
    { name: 'complete one never started', session: session({}, [instance('a')]), instanceId: 'a', action: 'complete' },
    { name: 'reset', session: session({}, [running('a', { target_duration_seconds: 120 })]), instanceId: 'a', action: 'reset' },
].map((entry) => ({
    ...entry,
    extraData: entry.extraData || {},
    instances: applyTimerAction(entry.session.activity_instances, {
        instanceId: entry.instanceId, action: entry.action, at, sessionPaused: Boolean(entry.session.is_paused), extraData: entry.extraData || {},
    }),
}));

const pauseSession = session({}, [running('a'), instance('b'), running('c', { is_paused: true, last_paused_at: '2026-11-27T10:15:00.000Z' })]);
const pausedSession = session({ is_paused: true, last_paused_at: '2026-11-27T10:20:00.000Z', total_paused_seconds: 45 },
    [running('a', { is_paused: true, last_paused_at: '2026-11-27T10:20:00.000Z', total_paused_seconds: 15 }), instance('b')]);
const fields = (next) => {
    const { activity_instances: _instances, attributes: _attributes, ...rest } = next;
    return rest;
};
const pauseCases = [
    { name: 'pause', action: 'pause', session: pauseSession, ...(({ session: s, instances }) => ({ expected: fields(s), instances }))(applySessionPause(pauseSession, pauseSession.activity_instances, at)) },
    { name: 'resume', action: 'resume', session: pausedSession, ...(({ session: s, instances }) => ({ expected: fields(s), instances }))(applySessionResume(pausedSession, pausedSession.activity_instances, at)) },
];

const completionCases = [
    { name: 'complete', session: session(), completed: true },
    { name: 'complete while paused', session: session({ is_paused: true, last_paused_at: '2026-11-27T10:20:00.000Z', total_paused_seconds: 120 }), completed: true },
    { name: 'complete with a recorded end', session: session({ session_end: '2026-11-27T10:25:00.000Z', total_paused_seconds: 60 }), completed: true },
    { name: 'complete a quick session', session: session({ session_type: 'quick' }), completed: true, quick: true },
    { name: 'uncomplete', session: session({ completed: true, completed_at: at, session_end: at, total_duration_seconds: 1800 }), completed: false },
].map((entry) => ({ ...entry, expected: fields(applySessionCompletion(entry.session, entry.completed, at, { quick: Boolean(entry.quick) })) }));

const withSets = instance('a', {
    sets: [{ id: 'set-1', status: 'done', completed: true, duration_seconds: null, notes: null,
        metrics: [{ metric_id: 'm1', split_id: null, value: 10 }] }],
    metrics: [{ metric_definition_id: 'm2', value: '5' }, { metric_id: 'm3', value: '' }],
});
const updateCases = [
    { name: 'sets, a blank metric dropped', updates: { sets: [
        { id: 'set-1', status: 'done', completed: true, metrics: [{ metric_id: 'm1', split_id: null, value: 12 }, { metric_id: 'm4', value: ' ' }] },
        { id: 'set-2', metrics: [] },
    ] } },
    { name: 'single metrics, typed as text', updates: { metrics: [
        { metric_id: 'm2', value: '7.5' }, { metric_definition_id: 'm3', split_definition_id: 's1', value: '3' }, { metric_id: 'm5', value: '' },
    ] } },
    { name: 'times', updates: { time_start: '2026-11-27T10:05:00.000Z', time_stop: '2026-11-27T10:15:00.000Z' } },
].map((entry) => {
    const request = buildInstanceUpdateRequest({ rootId, sessionId: 'session-1', instance: withSets, updates: entry.updates });
    return {
        ...entry,
        instance: withSets,
        method: request.method.toUpperCase(),
        path: request.url.replace(/^\//, ''),
        body: { ...request.body, ...instanceBase(withSets, entry.updates) },
    };
});

const slots = [
    { id: '11111111-1111-4111-8111-111111111111', sort_order: 0, has_sets: true, activity_instance_id: 'slot-instance-a',
        activity_definition_id: 'def-a', activity_name: 'Push-ups', has_metrics: true },
    { id: '22222222-2222-4222-8222-222222222222', sort_order: 1, has_sets: false, activity_instance_id: null,
        activity_definition_id: 'def-b', activity_name: 'Plank', has_metrics: true },
];
const roundOne = {
    id: 'round-1', round_number: 1, tags: [], members: [
        { id: 'm1', circuit_run_slot_id: slots[0].id, metrics: [{ metric_definition_id: 'reps', metric_id: 'reps', split_id: null, value: 12 }] },
        { id: 'm2', circuit_run_slot_id: slots[1].id, metrics: [] },
    ],
};
const roundTwo = { id: 'round-2', round_number: 2, tags: [], members: [
    { id: 'm3', circuit_run_slot_id: slots[0].id, metrics: [] }, { id: 'm4', circuit_run_slot_id: slots[1].id, metrics: [] }] };
const roundThree = { id: 'round-3', round_number: 3, tags: [], members: [
    { id: 'm5', circuit_run_slot_id: slots[0].id, metrics: [{ metric_definition_id: 'reps', metric_id: 'reps', split_id: null, value: 9 }] }] };
const circuitRun = {
    id: 'run-1', name: 'Core', status: 'planned', time_start: null, time_stop: null, duration_seconds: null,
    total_paused_seconds: 0, completed_at: null, is_paused: false, tags: [], slots, round_count: 3,
    rounds: [roundOne, roundTwo, roundThree],
};
const started = { ...circuitRun, status: 'active', time_start: '2026-11-27T10:10:00.000Z', total_paused_seconds: 30 };
const circuitDefinition = {
    id: 'circuit-def', version: 3, name: 'Core', description: 'Two moves',
    slots: [
        { id: '55555555-5555-4555-8555-555555555555', sort_order: 0, activity_definition_id: 'def-a',
            activity: { id: 'def-a', name: 'Push-ups', has_sets: true, has_metrics: true, metric_definitions: [{ id: 'reps', name: 'Reps' }] } },
        { id: '66666666-6666-4666-8666-666666666666', sort_order: 1, activity_definition_id: 'def-b',
            activity: { id: 'def-b', name: 'Plank', has_sets: false, has_metrics: false } },
    ],
};
const circuitCases = {
    run: circuitRun,
    start: patchRun(circuitRun, 'startRun', at),
    complete: patchRun(started, 'completeRun', at),
    reset: patchRun(started, 'resetRun', at),
    removeRound: removeRoundFromRun(circuitRun, 'round-2'),
    cascade: cascadeMemberMetric(circuitRun, { memberId: 'm1', metricId: 'reps' }),
    createdInstanceIds: [],
    newRoundId: '33333333-3333-4333-8333-333333333333',
    definition: circuitDefinition,
    tagRunAdd: applyTagChange({ ...circuitRun, tags: [{ id: 't1', definition_id: 'd1', name: 'Warm up', color: null, sort_order: 0 }] },
        { data: { definition_id: 'd2', name: 'Heavy', color: '#ff0000', assigned: true } }),
    tagRunRemove: applyTagChange({ ...circuitRun, tags: [{ id: 't1', definition_id: 'd1', name: 'Warm up', color: null, sort_order: 0 }] },
        { data: { name: ' warm  UP ', assigned: false } }),
    tagRunReplace: applyTagChange({ ...circuitRun, tags: [
        { id: 't1', definition_id: 'd1', name: 'Easy', color: null, sort_order: 0 }, { id: 't2', definition_id: 'd2', name: 'Outdoor', color: null, sort_order: 1 },
    ] }, { data: { definition_id: 'd3', name: 'Hard', assigned: true }, replaces: ['d1'] }),
    tagRoundAdd: applyTagChange(circuitRun, { roundId: 'round-2', data: { name: 'Fast', assigned: true } }),
    createdRunId: '44444444-4444-4444-8444-444444444444',
    created: await buildPlaceholderRun(circuitDefinition, { runId: '44444444-4444-4444-8444-444444444444', sessionId: 'session-1', rootId, now: at }),
    newRound: await buildPlaceholderRound(slots, { roundId: '33333333-3333-4333-8333-333333333333', roundNumber: 4, tags: [] }),
};

circuitCases.createdInstanceIds = placeholderCircuitInstances(circuitCases.created, { sessionId: 'session-1', rootId }).map((instance) => instance.id);
delete circuitCases.created._pendingSync;
const cases = { at, rootId, circuit: circuitCases, timer: timerCases, pause: pauseCases, completion: completionCases, instanceUpdate: updateCases };
writeFixture(root, 'session_op_cases.json', cases);
if (!checking) console.log('Wrote tests/fixtures/session_op_cases.json');
