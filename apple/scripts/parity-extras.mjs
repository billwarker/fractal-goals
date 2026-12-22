#!/usr/bin/env node
/**
 * Adds what the showcase seed lacks for side-by-side captures, through the API of
 * scripts/browser_test_server.py: a circuit in an in-progress session, a session template on an
 * upcoming program day, and a saved Analytics view on a goal. Idempotent (looks each up by name first),
 * and it leaves the seed itself alone, so the web's visual sweep baselines don't move.
 *
 *   cd client && node ../apple/scripts/parity-extras.mjs
 */
import { createRequire } from 'node:module';

import { SHOWCASE_ROOT_ID } from '../../client/e2e/demoIds.js';

const { request } = createRequire(`${process.cwd()}/`)('@playwright/test');
const BASE = process.env.PARITY_BASE_URL || 'http://127.0.0.1:8012';
const ROOT = SHOWCASE_ROOT_ID;

const api = await request.newContext({ baseURL: `${BASE}/api/` });
const login = await api.post('auth/login', { data: { username_or_email: 'sweep_admin', password: 'SweepAdmin123!' } });
if (!login.ok()) throw new Error(`login failed: ${login.status()}`);
const { token, access_token: accessToken } = await login.json();
const headers = { Authorization: `Bearer ${token || accessToken}` };
const call = async (method, path, data) => {
    const response = await api.fetch(path, { method, headers, ...(data === undefined ? {} : { data }) });
    if (!response.ok()) throw new Error(`${method} ${path}: ${response.status()} ${await response.text()}`);
    return response.status() === 204 ? null : response.json();
};

// A circuit definition, and a session in progress that runs it.
const circuits = await call('GET', `${ROOT}/circuits`);
let circuit = (Array.isArray(circuits) ? circuits : circuits.items || []).find((item) => item.name === 'Warm-up circuit');
if (!circuit) {
    circuit = await call('POST', `${ROOT}/circuits`, {
        name: 'Warm-up circuit',
        description: 'Scales then comping, twice through',
        slots: [{ activity_definition_id: 'sweep-activity-scales' }, { activity_definition_id: 'sweep-activity-comping' }],
    });
}
const sessions = await call('GET', `${ROOT}/sessions`, undefined).catch(() => []);
const list = Array.isArray(sessions) ? sessions : sessions.sessions || [];
let session = list.find((item) => item.name === 'Circuit practice');
if (!session) {
    session = await call('POST', `${ROOT}/sessions`, {
        name: 'Circuit practice',
        template_id: 'sweep-template',
        session_start: new Date(Date.now() - 20 * 60 * 1000).toISOString(),
    });
    await call('POST', `${ROOT}/sessions/${session.id}/circuit-runs`, { circuit_definition_id: circuit.id, section_index: 0 });
}

// The session template on the next scheduled program day, so the Days view has a plan.
const program = await call('GET', `${ROOT}/programs/sweep-program`);
// This machine's date, as the seed and the runners count days (not UTC's).
const today = new Date().toLocaleDateString('en-CA');
const day = (program.days || []).find((candidate) => (candidate.scheduled_dates || []).some((date) => date > today))
    || (program.days || [])[0];
if (day && !(day.templates || []).length) {
    await call('PUT', `${ROOT}/programs/sweep-program/days/${day.id}`, {
        name: day.name,
        template_ids: ['sweep-template'],
        template_configs: [{ template_id: 'sweep-template', is_required: true, order: 0 }],
        day_of_week: day.day_of_week || [],
        repeat_every_weeks: day.repeat_every_weeks || 1,
        scheduled_dates: day.scheduled_dates || [],
        activity_conditions: [],
        completion_min_templates: null,
        goal_ids: day.goal_ids || [],
    });
}

// A saved scatter view on a goal.
const views = await call('GET', `roots/${ROOT}/dashboards`);
let view = (Array.isArray(views) ? views : views.data || views.dashboards || []).find((item) => item.name === 'Scales: tempo against reps');
if (!view) {
    // Created, the view comes back as `{data, message}` (DashboardService.create_dashboard).
    const created = await call('POST', `roots/${ROOT}/dashboards`, {
        name: 'Scales: tempo against reps',
        kind: 'view',
        layout: {
            type: 'analytics_view',
            version: 1,
            profile: {
                selectedCategory: 'activities',
                selectedVisualization: 'scatterPlot',
                selectedActivity: { id: 'sweep-activity-scales' },
                visualizationStateByKey: {
                    'activities:scatterPlot': { metricX: 'sweep-metric-scales-0', metricY: 'sweep-metric-scales-1', setsHandling: 'top' },
                },
            },
        },
    });
    view = created.data || created;
}
const charts = await call('GET', `${ROOT}/goals/sweep-goal-ii-v-i/charts`);
if (!(charts.charts || []).some((chart) => chart.dashboard_id === view.id)) {
    await call('POST', `${ROOT}/goals/sweep-goal-ii-v-i/charts`, { dashboard_id: view.id });
}

// A Left/Right activity done once before, and again in the session in progress with its first set filled and its
// second empty: Session Detail's split rows, progress hints and cascade buttons.
const activityList = await call('GET', `${ROOT}/activities`);
let squats = (Array.isArray(activityList) ? activityList : activityList.activities || []).find((item) => item.name === 'Split squats');
if (!squats) {
    squats = await call('POST', `${ROOT}/activities`, {
        name: 'Split squats', has_sets: true, has_metrics: true, has_splits: true,
        metrics: [{ name: 'Weight', unit: 'Lbs', input_type: 'number', track_progress: true },
            { name: 'Reps', unit: 'Count', input_type: 'integer', track_progress: true }],
        splits: [{ name: 'Left' }, { name: 'Right' }],
    });
}
// Its metrics track progress (the hints compare them), as the seed's own do.
if ((squats.metric_definitions || []).some((metric) => !metric.track_progress)) {
    squats = await call('PUT', `${ROOT}/activities/${squats.id}`, {
        ...squats,
        metrics: squats.metric_definitions.map((metric) => ({ ...metric, track_progress: true })),
        splits: squats.split_definitions,
    });
}
const metricIds = (squats.metric_definitions || []).map((metric) => metric.id);
const splitIds = (squats.split_definitions || []).map((split) => split.id);
const filledSet = (weight, reps) => ({
    metrics: splitIds.flatMap((splitId) => [
        { metric_id: metricIds[0], split_id: splitId, value: weight },
        { metric_id: metricIds[1], split_id: splitId, value: reps },
    ]),
});
const addSquats = async (sessionId, sets) => {
    const added = await call('POST', `${ROOT}/sessions/${sessionId}/activities`, { activity_definition_id: squats.id });
    const instanceId = added.id || added.instance?.id || added.activity_instance?.id;
    await call('PUT', `${ROOT}/activity-instances/${instanceId}`, { session_id: sessionId, activity_definition_id: squats.id, sets });
    return instanceId;
};
// Done before: a quick session logged complete (only one session may be in progress), dated a day before the session
// in progress started, so the server compares with it.
const runningStart = Date.parse(session.session_start ?? session.attributes?.session_start ?? new Date().toISOString());
const earlier = list.find((item) => item.name === 'Split squats, last time');
if (earlier && Date.parse(earlier.session_start ?? earlier.attributes?.session_start) >= runningStart) {
    await call('DELETE', `${ROOT}/sessions/${earlier.id}`);
}
if (!earlier || Date.parse(earlier.session_start ?? earlier.attributes?.session_start) >= runningStart) {
    await call('POST', `${ROOT}/sessions/quick-complete`, {
        name: 'Split squats, last time',
        session_start: new Date(runningStart - 24 * 3600 * 1000).toISOString(),
        activity_instances: [{
            activity_definition_id: squats.id, completed: true, has_sets: true,
            sets: [filledSet(60, 6), filledSet(60, 6)].map((set) => ({ ...set, completed: true })),
        }],
    });
}
const current = await call('GET', `${ROOT}/sessions/${session.id}`);
if (!(current.activity_instances || []).some((instance) => instance.activity_definition_id === squats.id)) {
    await addSquats(session.id, [filledSet(55, 5), { metrics: [] }]);
}

// --- Programs fixtures (Agent B) ---
// Idempotent fixtures for Programs parity states: completed block, empty program, calendar event, overdue deadline.
const addDaysISO = (isoDate, delta) => {
    const dt = new Date(`${isoDate}T12:00:00Z`);
    dt.setUTCDate(dt.getUTCDate() + delta);
    return dt.toISOString().slice(0, 10);
};
const programsList = await call('GET', `${ROOT}/programs`).catch(() => []);
const allPrograms = Array.isArray(programsList) ? programsList : programsList.programs || [];
if (!allPrograms.some((p) => p.name === 'Empty study program')) {
    await call('POST', `${ROOT}/programs`, {
        name: 'Empty study program',
        description: 'Fixture program with no blocks or days',
        start_date: addDaysISO(today, 90),
        end_date: addDaysISO(today, 120),
        goal_ids: program.goal_ids || ['sweep-goal-ii-v-i'],
    }).catch(() => {});
}
const existingBlocks = program.blocks || [];
const hasCompletedBlock = existingBlocks.some((b) => (b.end_date || '').slice(0, 10) < today);
if (!hasCompletedBlock) {
    const progStart = (program.start_date || addDaysISO(today, -14)).slice(0, 10);
    const earliestBlockStart = existingBlocks
        .map((b) => (b.start_date || '').slice(0, 10))
        .filter(Boolean)
        .sort()[0];
    const blockEnd = earliestBlockStart && earliestBlockStart > progStart
        ? addDaysISO(earliestBlockStart, -1)
        : addDaysISO(today, -2);
    if (progStart <= blockEnd && blockEnd < today) {
        await call('POST', `${ROOT}/programs/sweep-program/blocks`, {
            name: 'Completed foundations',
            start_date: progStart,
            end_date: blockEnd,
            color: '#6366F1',
            track_weeks: true,
        }).catch(() => {});
    }
}
const existingPeriods = await call('GET', `${ROOT}/calendar-periods`).catch(() => []);
const periodsArr = Array.isArray(existingPeriods) ? existingPeriods : existingPeriods.periods || [];
if (!periodsArr.some((p) => p.name === 'Travel week')) {
    await call('POST', `${ROOT}/calendar-periods`, {
        name: 'Travel week',
        kind: 'travel',
        start_date: addDaysISO(today, 10),
        end_date: addDaysISO(today, 12),
        protects_streaks: true,
        notes: 'Fixture event for period banner and overview list',
    }).catch(() => {});
}
const existingGoals = await call('GET', `${ROOT}/goals`).catch(() => []);
const goalsArr = Array.isArray(existingGoals) ? existingGoals : existingGoals.goals || [];
if (!goalsArr.some((g) => g.name === 'Overdue sight-reading check')) {
    await call('POST', `${ROOT}/goals`, {
        name: 'Overdue sight-reading check',
        parent_id: 'sweep-goal-ii-v-i',
        type: 'Short Term Goal',
        deadline: addDaysISO(today, -5),
    }).catch(() => {});
}
// --- End Programs fixtures (Agent B) ---

// A tag used on a session's activity, so Manage Activity Tags shows usage ("Used on …", "1 instance").
const catalog = await call('GET', `${ROOT}/activity-tags`);
let tag = (catalog.tags || []).find((item) => item.name === 'ear-training');
if (!tag) tag = (await call('POST', `${ROOT}/activity-tags`, { name: 'ear-training', color: '#EAB308', family_id: null })).tag || null;
tag = tag?.id ? tag : ((await call('GET', `${ROOT}/activity-tags`)).tags || []).find((item) => item.name === 'ear-training');
if (tag && !(tag.usage?.tagged_instances > 0)) {
    await call('PUT', `${ROOT}/activity-instances/sweep-quick-transcribe/tags`, { tag_ids: [tag.id] });
}

// A one-off link under Learn Blue Bossa (its child "Memorise the Blue Bossa head"), so Goal Details' "Logged one-off"
// section shows (recipe goals.detail.activities.one-off). Linking is idempotent.
await call('POST', `${ROOT}/activity-instances/sweep-quick-transcribe/goals`, { goal_id: 'sweep-goal-bossa-head' });

// An archived template, so Templates' folded "Archived templates" section and its cards' Reactivate action show.
const templates = await call('GET', `${ROOT}/session-templates`);
const templateList = Array.isArray(templates) ? templates : templates.templates || templates.data || [];
if (!templateList.some((item) => item.name === 'Retired warm-up')) {
    const source = templateList.find((item) => item.id === 'sweep-template');
    await call('POST', `${ROOT}/session-templates`, {
        name: 'Retired warm-up',
        description: 'Archived fixture template',
        template_data: source?.template_data || { sections: [] },
        is_archived: true,
    });
}

console.log(`Extras ready: circuit session ${session.id}, program day ${day?.id}, view ${view.id}`);
await api.dispose();
