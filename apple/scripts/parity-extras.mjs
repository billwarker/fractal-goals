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

const { request } = createRequire(`${process.cwd()}/`)('@playwright/test');
const BASE = process.env.PARITY_BASE_URL || 'http://127.0.0.1:8012';
const ROOT = 'sweep-showcase-root';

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
const today = new Date().toISOString().slice(0, 10);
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
    view = await call('POST', `roots/${ROOT}/dashboards`, {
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
}
const charts = await call('GET', `${ROOT}/goals/sweep-goal-ii-v-i/charts`);
if (!(charts.charts || []).some((chart) => chart.dashboard_id === view.id)) {
    await call('POST', `${ROOT}/goals/sweep-goal-ii-v-i/charts`, { dashboard_id: view.id });
}

console.log(`Extras ready: circuit session ${session.id}, program day ${day?.id}, view ${view.id}`);
await api.dispose();
