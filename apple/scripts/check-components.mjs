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
//
// With `--since <base>` (CI on pull requests, pre-push) it is also the cross-platform gate
// (planning/inheritance-and-flowtree-time-2026-12.md, Phase 0): each web component or ported web module
// this branch changes must ship on the iPhone in the same branch, or be acknowledged in
// apple/parity-pending.json. See branchGate below. `--pending-age <days>` (nightly) fails on
// acknowledgements left pending longer than that.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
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

// The cross-platform gate. Every changed web component (its file or a CSS module it imports) that isn't
// web-only, and every changed web module a Swift file says it ports, needs one of:
//   - for a component, `verified.webHash` equal to today's (the iPhone was matched against this web:
//     `node client/scripts/parity-stamp.mjs <id>` after checking it side by side, or parity:diff --update);
//   - for a ported module, a change to one of its Swift ports on the same branch;
//   - an acknowledgement in apple/parity-pending.json for today's hash: `pending` (the iPhone follows,
//     with a reason and an issue; expires) or `no-visible-change` (a refactor the iPhone needn't follow).
// A new overlay or screen also needs a visual-sweep surface (client/e2e/sweep/manifest.js `components`),
// so it is captured at phone and desktop widths.
const PENDING = 'apple/parity-pending.json';
const pendingPath = path.join(root, PENDING);
const pending = fs.existsSync(pendingPath) ? JSON.parse(fs.readFileSync(pendingPath, 'utf8')) : { acknowledged: [] };
const shortHash = (text) => createHash('sha1').update(text).digest('hex').slice(0, 16);
const cssOf = (web) => [...read(web).matchAll(/['"](\.[^'"]+\.module\.css)['"]/g)].map(([, spec]) => path.join(path.dirname(web), spec));

/** Web modules (client/src/**.js) each Swift file says it ports, by the path or file name it cites. */
function logicPorts() {
    const webModules = new Map();
    const walk = (dir) => fs.readdirSync(path.join(root, dir)).forEach((name) => {
        const rel = path.join(dir, name);
        if (fs.statSync(path.join(root, rel)).isDirectory()) { if (name !== '__tests__') walk(rel); } else if (/\.js$/.test(name)) {
            webModules.set(name, webModules.has(name) ? null : rel);
        }
    });
    walk('client/src');
    const ports = new Map();
    const swift = (dir) => fs.readdirSync(path.join(root, dir)).forEach((name) => {
        const rel = path.join(dir, name);
        if (fs.statSync(path.join(root, rel)).isDirectory()) return swift(rel);
        if (!name.endsWith('.swift')) return;
        for (const [, cited] of read(rel).matchAll(/([\w/]*\w+\.js)\b/g)) {
            const web = webModules.get(path.basename(cited));
            if (web) (ports.get(web) ?? ports.set(web, new Set()).get(web)).add(rel);
        }
    });
    swift('apple/FractalKit/Sources');
    return ports;
}

function branchGate(base) {
    const git = (...args) => execFileSync('git', args, { cwd: root, stdio: ['ignore', 'pipe', 'pipe'] }).toString().trim();
    const mergeBase = git('merge-base', base, 'HEAD');
    // Committed, staged, unstaged and new files: the gate runs before a commit as well as in CI.
    const changed = new Set([
        ...git('diff', '--name-only', mergeBase).split('\n'),
        ...git('ls-files', '--others', '--exclude-standard').split('\n'),
    ].filter(Boolean));
    let baseCatalog = {};
    try { baseCatalog = JSON.parse(git('show', `${mergeBase}:apple/components.catalog.json`)).components; } catch { /* first catalogue */ }
    const acknowledged = new Set(pending.acknowledged.map((ack) => `${ack.component}@${ack.webHash}`));
    const acked = (id, hash) => acknowledged.has(`${id}@${hash}`);
    const manifest = read('client/e2e/sweep/manifest.js');
    const swept = new Set([...manifest.matchAll(/components: \[([^\]]*)\]/g)].flatMap(([, list]) => [...list.matchAll(/'([^']+)'/g)].map((m) => m[1])));
    const unmatched = [];
    for (const [id, entry] of Object.entries(catalog)) {
        const owner = entry.coveredBy ? catalog[entry.coveredBy] : entry;
        if (entry.status === 'web-only' || owner?.status === 'web-only') continue;
        if (![entry.web, ...cssOf(entry.web)].some((file) => changed.has(file))) continue;
        const isNew = !baseCatalog[id];
        if (isNew && ['overlay', 'screen'].includes(entry.layer) && !swept.has(id) && !acked(id, entry.webHash)) {
            problems.push(`${id}: a new ${entry.layer} with no visual-sweep surface: list it in a client/e2e/sweep/manifest.js surface's \`components\``);
        }
        // A new entry's `mapped` stamp is the catalogue's automatic seed for anything with a native type, not a
        // check: it must be stamped (parity-stamp.mjs, parity:diff) like any other change.
        const stamped = entry.verified?.webHash === entry.webHash && !(isNew && entry.verified?.method === 'mapped');
        if (stamped || acked(id, entry.webHash)) continue;
        unmatched.push(`${id} [${entry.layer}${isNew ? ', new' : ''}] → ${entry.native ?? entry.coveredBy ?? 'no iPhone view'} (webHash ${entry.webHash})`);
    }
    for (const [web, swiftFiles] of logicPorts()) {
        if (!changed.has(web)) continue;
        if ([...swiftFiles].some((file) => changed.has(file))) continue;
        const id = `logic:${web}`;
        const hash = shortHash(read(web));
        if (!acked(id, hash)) unmatched.push(`${id} → ${[...swiftFiles].join(', ')} unchanged (webHash ${hash})`);
    }
    if (unmatched.length) {
        problems.push(`This branch changes the web without the iPhone (${unmatched.length}):\n    ${unmatched.join('\n    ')}\n  Build each on the iPhone in this branch (then \`node client/scripts/parity-stamp.mjs <id>\` once checked side by side),\n  or acknowledge it in ${PENDING}: {"component", "webHash", "kind": "pending" | "no-visible-change", "reason", "issue"?, "addedOn"}.`);
    }
}

const ACK_KINDS = new Set(['pending', 'no-visible-change']);
for (const ack of pending.acknowledged) {
    const label = `${PENDING}: ${ack.component}`;
    if (!ACK_KINDS.has(ack.kind)) problems.push(`${label} has kind "${ack.kind}" (pending or no-visible-change)`);
    if (!ack.reason) problems.push(`${label} needs a reason`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(ack.addedOn || '')) problems.push(`${label} needs addedOn (YYYY-MM-DD)`);
    // Acknowledgements hold for one web fingerprint: a later web change asks again, and one the iPhone
    // has since matched is done.
    if (ack.component.startsWith('logic:')) {
        const web = ack.component.slice('logic:'.length);
        if (!fs.existsSync(path.join(root, web))) problems.push(`${label}: ${web} no longer exists; remove it`);
        else if (shortHash(read(web)) !== ack.webHash) problems.push(`${label} is for an older version of ${web}; remove it or acknowledge today's`);
    } else if (!catalog[ack.component]) {
        problems.push(`${label} is not in the catalogue; remove it`);
    } else if (catalog[ack.component].webHash !== ack.webHash) {
        problems.push(`${label} is for an older web fingerprint (now ${catalog[ack.component].webHash}); remove it or acknowledge today's`);
    } else if (catalog[ack.component].verified?.webHash === ack.webHash) {
        problems.push(`${label} is matched on the iPhone now; remove the acknowledgement`);
    }
}
const ageIndex = process.argv.indexOf('--pending-age');
if (ageIndex > 0) {
    const days = Number(process.argv[ageIndex + 1]);
    const cutoff = Date.now() - days * 86_400_000;
    for (const ack of pending.acknowledged) {
        if (ack.kind === 'pending' && Date.parse(ack.addedOn) < cutoff) problems.push(`${PENDING}: ${ack.component} has been pending since ${ack.addedOn} (over ${days} days): build it on the iPhone`);
    }
}
const sinceIndex = process.argv.indexOf('--since');
if (sinceIndex > 0) branchGate(process.argv[sinceIndex + 1]);

if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}
const counts = Object.values(catalog).reduce((sum, entry) => {
    const key = entry.coveredBy ? 'covered' : entry.status;
    return { ...sum, [key]: (sum[key] || 0) + 1 };
}, {});
console.log(`Components: ${Object.keys(catalog).length} catalogued (${Object.entries(counts).map(([k, v]) => `${v} ${k}`).join(', ')}); ${gaps.length} known gaps.`);
