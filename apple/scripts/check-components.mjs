#!/usr/bin/env node
// Holds apple/components.catalog.json to the web app and the iPhone app
// (planning/iphone-component-parity-system-2026-11-30.md). It fails when:
//   - the catalogue isn't current with the web components (a new one unclassified, a removed one kept);
//   - an entry names a native type that doesn't exist, or a status it can't have;
//   - ComponentSpecs.swift is stale against the measured specs, or (with --strict, as Apple CI runs it)
//     the measured specs are stale against the web they came from: without it that only warns, so web
//     work isn't held up;
//   - a new gap appears that isn't in apple/parity-backlog.json: an overlay with no surface recipe, a
//     primitive with no gallery specimen, a screen PARITY.md calls native that still uses a component
//     with no iPhone equivalent, or a state of a component in the catalogue's `stateScope` that no recipe
//     checkpoint covers and no decision accounts for (planning/iphone-state-parity-2026-12-08.md §1);
//   - a component outside the scope has more uncovered states than the backlog's `stateDebt` records;
//   - a state decision isn't one of n/a-touch, n/a-phone (with a reason) or an approved deviation.
// Known gaps live in the backlog, which only shrinks: `--update-backlog` rewrites it from today's gaps,
// for a change that closes some (or, with a reason in the commit, deliberately accepts new ones).
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const BACKLOG = 'apple/parity-backlog.json';
const STATUSES = new Set(['matched', 'partial', 'missing', 'web-only', 'native-only']);
const LAYERS = new Set(['primitive', 'composite', 'feature', 'overlay', 'screen']);

const problems = [];
try {
    execFileSync('node', ['client/scripts/catalog-components.mjs', '--check'], { cwd: root, stdio: 'pipe' });
} catch (error) {
    problems.push(error.stderr.toString().trim() || 'The component catalogue is out of date.');
}

const catalog = JSON.parse(read('apple/components.catalog.json')).components;
for (const [id, entry] of Object.entries(catalog)) {
    if (!STATUSES.has(entry.status)) problems.push(`${id}: unknown status "${entry.status}"`);
    if (!LAYERS.has(entry.layer)) problems.push(`${id}: unknown layer "${entry.layer}"`);
    if (entry.status === 'web-only' && !entry.reason) problems.push(`${id}: web-only needs a reason`);
    if (entry.coveredBy) {
        if (entry.coveredBy === id) problems.push(`${id}: coveredBy cannot point to itself`);
        else if (!catalog[entry.coveredBy]) problems.push(`${id}: coveredBy "${entry.coveredBy}" does not exist in the catalogue`);
        else if (!catalog[entry.coveredBy].native) problems.push(`${id}: coveredBy "${entry.coveredBy}" has no native view`);
        else if (entry.status !== catalog[entry.coveredBy].status) {
            problems.push(`${id}: status "${entry.status}" does not match coveredBy owner "${entry.coveredBy}" (${catalog[entry.coveredBy].status})`);
        }
    }
    if (['matched', 'partial'].includes(entry.status) && !entry.native && !entry.coveredBy && entry.layer !== 'screen') {
        problems.push(`${id}: ${entry.status} but names no native type`);
    }
    if (entry.native) {
        const [file, type] = entry.native.split('#');
        const full = path.join('apple/FractalKit/Sources', file);
        if (!fs.existsSync(path.join(root, full))) problems.push(`${id}: native file ${full} doesn't exist`);
        else if (type && !new RegExp(`(struct|enum|class) ${type}\\b`).test(read(full))) problems.push(`${id}: ${full} declares no ${type}`);
    }
    for (const [state, { decision, reason, approved } = {}] of Object.entries(entry.stateDecisions || {})) {
        if (!['n/a-touch', 'n/a-phone', 'deviation'].includes(decision)) problems.push(`${id}: state ${state} has decision "${decision}" (n/a-touch, n/a-phone or deviation)`);
        else if (decision !== 'n/a-touch' && !reason) problems.push(`${id}: state ${state} is ${decision} without a reason`);
        else if (decision === 'deviation' && !approved) problems.push(`${id}: deviation for state ${state} isn't approved`);
    }
    for (const enhancement of entry.enhancements || []) {
        if (!['affordance', 'deviation'].includes(enhancement.kind)) problems.push(`${id}: enhancement ${enhancement.id} needs kind affordance or deviation`);
        if (enhancement.kind === 'deviation' && !enhancement.approved) problems.push(`${id}: deviation ${enhancement.id} isn't approved`);
        if (entry.status !== 'matched') problems.push(`${id}: enhancement ${enhancement.id} on a component that isn't matched yet (baseline first)`);
    }
}

// The measured specs (tests/fixtures/component_specs.json) against the web they were measured from, and
// the Swift generated from them. No browser: hashes only.
const SPECS = 'tests/fixtures/component_specs.json';
const specs = fs.existsSync(path.join(root, SPECS)) ? JSON.parse(read(SPECS)) : { sources: {}, specimens: {} };
const { specSourceHash } = await import(path.join(root, 'client/scripts/catalog-components.mjs'));
const staleSpecs = Object.entries(specs.sources).filter(([id]) => !catalog[id] || specSourceHash(id, catalog) !== specs.sources[id]).map(([id]) => id);
if (staleSpecs.length) {
    // Web work isn't held up by it; iPhone work (Apple CI, --strict) builds from current specs.
    const message = `Component specs are stale for ${staleSpecs.join(', ')}: run node client/scripts/extract-component-specs.mjs, then node apple/scripts/generate-component-specs.mjs`;
    if (process.argv.includes('--strict')) problems.push(message);
    else console.warn(`! ${message}`);
}
try {
    execFileSync('node', ['apple/scripts/generate-component-specs.mjs', '--check'], { cwd: root, stdio: 'pipe' });
} catch (error) {
    problems.push(error.stderr.toString().trim());
}

// Today's gaps.
const parity = read('apple/PARITY.md');
const routeStatus = new Map([...parity.matchAll(/^\| `(\/[^`]+)` \| ([^|]+?) \| ([^|]+?) \|$/gm)].map((m) => [m[1], m[2]]));
const gaps = [];
for (const [id, entry] of Object.entries(catalog)) {
    if (entry.layer === 'overlay' && entry.status !== 'web-only' && !(entry.recipes || []).length) gaps.push(`recipe: ${id}`);
    if (entry.layer === 'primitive' && entry.status !== 'web-only' && !(entry.gallery || []).length) gaps.push(`specimen: ${id}`);
}
const tree = (id, seen = new Set()) => {
    if (seen.has(id) || !catalog[id]) return seen;
    seen.add(id);
    catalog[id].imports.forEach((child) => tree(child, seen));
    return seen;
};
for (const [id, entry] of Object.entries(catalog)) {
    if (entry.layer !== 'screen' || routeStatus.get(entry.route) !== 'native') continue;
    for (const child of tree(id)) {
        if (catalog[child].status === 'missing' && !catalog[child].coveredBy) {
            gaps.push(`native screen ${entry.route} uses ${child}, which has no iPhone equivalent`);
        }
    }
}
// States: each one in the scope covered or decided; elsewhere, no component gains uncovered states.
const stateDebt = {};
for (const [id, entry] of Object.entries(catalog)) {
    if (entry.status === 'web-only') continue;
    for (const state of entry.states || []) {
        if (!state.decision && !state.coveredBy?.length) gaps.push(`state: ${id}#${state.id}`);
    }
    if (entry.stateSummary?.uncovered) stateDebt[id] = entry.stateSummary.uncovered;
}
gaps.sort();

const backlogPath = path.join(root, BACKLOG);
if (process.argv.includes('--update-backlog')) {
    const about = 'Known parity gaps (apple/scripts/check-components.mjs). Only shrinks. stateDebt: uncovered states per component outside the catalogue\'s stateScope.';
    fs.writeFileSync(backlogPath, `${JSON.stringify({ about, gaps, stateDebt }, null, 2)}\n`);
    console.log(`Wrote ${BACKLOG}: ${gaps.length} known gaps, ${Object.values(stateDebt).reduce((a, b) => a + b, 0)} uncovered states outside the scope.`);
} else {
    const backlog = fs.existsSync(backlogPath) ? JSON.parse(fs.readFileSync(backlogPath, 'utf8')) : { gaps: [] };
    const known = new Set(backlog.gaps);
    for (const gap of gaps) if (!known.has(gap)) problems.push(`New gap: ${gap}`);
    const closed = [...known].filter((gap) => !gaps.includes(gap));
    if (closed.length) console.log(`${closed.length} backlog gap${closed.length === 1 ? '' : 's'} closed: run with --update-backlog to record it.`);
    // A component's uncovered states only fall. One new to the web is recorded by --update-backlog;
    // `npm run parity:behind` shows it meanwhile.
    for (const [id, count] of Object.entries(stateDebt)) {
        const recorded = backlog.stateDebt?.[id];
        if (recorded !== undefined && count > recorded) problems.push(`${id}: ${count} uncovered states, up from ${recorded} (cover them with a recipe checkpoint, or record a decision)`);
    }
}

if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}
const counts = Object.values(catalog).reduce((sum, entry) => {
    const key = entry.coveredBy ? 'covered' : entry.status;
    return { ...sum, [key]: (sum[key] || 0) + 1 };
}, {});
console.log(`Components: ${Object.keys(catalog).length} catalogued (${Object.entries(counts).map(([k, v]) => `${v} ${k}`).join(', ')}); ${gaps.length} known gaps.`);
