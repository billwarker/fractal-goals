#!/usr/bin/env node
// How close each iPhone screen is to mobile web, as one number per screen (planning/parity-burndown-agent-b-2026-12-08.md):
//   features  ticked items in the screen's apple/PARITY.md checklist
//   frames    recipe surfaces (× theme) that sit and size within 2pt (surface-diff.mjs)
//   contents  the share of the web's parts in place and painted the same, per surface (light), averaged
//   pixels    the surfaces' pixel scores, averaged
//   states    the screen's own components' states covered by a checkpoint or decided (the catalogue)
// weighted 30 / 15 / 25 / 10 / 20; a measure a screen has no data for drops out and the rest are reweighted.
// Reads the last surface-diff run (apple/.build/recipes/surfaces.json): run the recipes and surface-diff first.
//
//   node scripts/parity-assess.mjs [--json] [--only <screen,…>]
import fs from 'node:fs';
import path from 'node:path';

import { root } from './catalog-components.mjs';

const args = process.argv.slice(2);
const option = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : null);
const read = (file) => JSON.parse(fs.readFileSync(path.join(root, file), 'utf8'));

const WEIGHTS = { features: 0.30, frames: 0.15, contents: 0.25, pixels: 0.10, states: 0.20 };
/** Each screen: its PARITY.md checklist, the component its tree starts at, and its recipes' id prefixes. */
export const SCREENS = [
    ['Sign in', 'Sign in', 'modals/AuthModal', ['auth.']],
    ['Fractal list', 'Selection', 'pages/Selection', ['page.selection']],
    ['New Fractal', 'Selection', 'modals/GoalModal', ['selection.new-fractal']],
    ['Goals + Goal Detail', 'Goals', 'pages/FractalGoals', ['page.goals', 'goals.', 'header.']],
    ['Sessions', 'Sessions', 'pages/Sessions', ['page.sessions', 'sessions.']],
    ['Session Detail', 'Session Detail', 'pages/SessionDetail', ['session.']],
    ['Create Session', 'Create Session', 'pages/CreateSession', ['create-session']],
    ['Notes', 'Notes', 'pages/Notes', ['page.notes', 'notes.']],
    ['Programs', 'Programs', 'pages/ProgramCalendarPage', ['page.programs', 'programs.']],
    ['Analytics', 'Analytics', 'pages/Analytics', ['page.analytics', 'analytics.']],
    ['Activities', 'Activities', 'pages/ManageActivities', ['page.activities', 'activities.']],
    ['Templates', 'Templates', 'pages/CreateSessionTemplate', ['page.templates', 'templates.']],
    ['Settings', 'Settings', 'modals/SettingsModal', ['settings.']],
];

const catalog = read('apple/components.catalog.json').components;
const surfacesFile = path.join(root, 'apple/.build/recipes/surfaces.json');
const surfaces = fs.existsSync(surfacesFile) ? JSON.parse(fs.readFileSync(surfacesFile, 'utf8')) : {};
const webFile = path.join(root, 'apple/.build/recipes/web/results.json');
const web = fs.existsSync(webFile) ? JSON.parse(fs.readFileSync(webFile, 'utf8')) : {};

/** PARITY.md's feature checklists: ticked / all, by screen heading. */
const features = Object.fromEntries(fs.readFileSync(path.join(root, 'apple/PARITY.md'), 'utf8').split('\n### ').slice(1).map((block) => {
    const ticked = (block.match(/^- \[x\]/gm) || []).length;
    const open = (block.match(/^- \[ \]/gm) || []).length;
    return [block.split('\n')[0].trim(), ticked + open ? (100 * ticked) / (ticked + open) : null];
}));

/** The components under `id`, through their imports. */
function tree(id, seen = new Set()) {
    if (seen.has(id) || !catalog[id]) return seen;
    seen.add(id);
    catalog[id].imports.forEach((child) => tree(child, seen));
    return seen;
}

const mean = (values) => (values.length ? values.reduce((a, b) => a + b, 0) / values.length : null);

export function assess([name, checklist, start, prefixes]) {
    const keys = Object.keys(surfaces).filter((key) => prefixes.some((prefix) => key.startsWith(prefix)));
    const themed = keys.flatMap((key) => ['light', 'dark'].map((theme) => surfaces[key][theme]).filter((entry) => entry && !entry.error));
    const contents = keys.flatMap((key) => {
        const parts = surfaces[key].light?.parts;
        const webParts = web[key]?.light?.parts;
        if (!parts || !webParts?.length) return [];
        const off = parts.missing.length + parts.moved.length + parts.painted.length;
        return [Math.max(0, 1 - off / webParts.length)];
    });
    // The screen's own components: the shared primitives are measured by the gallery, not here.
    const own = [...tree(start)].filter((id) => catalog[id].status !== 'web-only' && catalog[id].layer !== 'primitive');
    let total = 0;
    let open = 0;
    for (const id of own) {
        for (const state of catalog[id].states || []) {
            total += 1;
            if (!state.decision && !state.coveredBy?.length) open += 1;
        }
        if (catalog[id].stateSummary) {
            total += catalog[id].stateSummary.total;
            open += catalog[id].stateSummary.uncovered;
        }
    }
    const measures = {
        features: features[checklist] ?? null,
        frames: themed.length ? (100 * themed.filter((entry) => entry.passes).length) / themed.length : null,
        contents: contents.length ? 100 * mean(contents) : null,
        pixels: mean(themed.map((entry) => entry.score).filter((score) => score != null).map((score) => 100 * score)),
        states: total ? (100 * (total - open)) / total : null,
    };
    const present = Object.entries(measures).filter(([, value]) => value != null);
    const weight = present.reduce((sum, [measure]) => sum + WEIGHTS[measure], 0);
    const parity = present.reduce((sum, [measure, value]) => sum + WEIGHTS[measure] * value, 0) / weight;
    const recipes = new Set(keys.map((key) => key.split('#')[0])).size;
    return { name, ...measures, parity, recipes, confidence: present.length === 5 && recipes >= 4 ? 'high' : recipes ? 'medium' : 'low (no recipes)' };
}

const only = option('--only')?.split(',');
const rows = SCREENS.filter(([name]) => !only || only.includes(name)).map(assess);
if (args.includes('--json')) {
    console.log(JSON.stringify(rows, null, 2));
} else {
    const cell = (value) => (value == null ? '–' : value.toFixed(0)).padStart(9);
    console.log(`${'Screen'.padEnd(22)}${['features', 'frames', 'contents', 'pixels', 'states', 'PARITY'].map((label) => label.padStart(9)).join('')}  confidence`);
    for (const row of rows) {
        console.log(`${row.name.padEnd(22)}${cell(row.features)}${cell(row.frames)}${cell(row.contents)}${cell(row.pixels)}${cell(row.states)}${`${row.parity.toFixed(0)}%`.padStart(9)}  ${row.confidence}`);
    }
    if (!only) console.log(`${'Overall'.padEnd(67)}${`${mean(rows.map((row) => row.parity)).toFixed(0)}%`.padStart(9)}`);
}
