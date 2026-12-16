#!/usr/bin/env node
/**
 * Where the iPhone app is behind the web (planning/iphone-component-parity-system-2026-11-30.md §4c).
 * Fast: hashing and git, no captures.
 *
 *   stale     the web component (or its CSS) changed since the iPhone last matched it, with the web
 *             commits since;
 *   missing   web screens, overlays, primitives and shared components with no iPhone equivalent;
 *   states    states the web added since the catalogue was last written (parity-states.mjs): each one for a
 *             component in the state scope, a count for the rest;
 *   specs     components whose measured specs predate a web change;
 *   orphaned  native types whose web counterpart is gone.
 * Grouped by the screens that use each component, most-used first.
 *
 *   npm run parity:behind                    # the whole list
 *   npm run parity:behind -- --since origin/main   # only what this branch's web changes put behind
 *   npm run parity:behind -- --markdown      # for a CI step summary (also written to $GITHUB_STEP_SUMMARY)
 */
import { execFileSync } from 'node:child_process';
import { appendFileSync, existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

import { buildCatalog, root, specSourceHash } from './catalog-components.mjs';

const args = process.argv.slice(2);
const option = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : null);
const since = option('--since');
const markdown = args.includes('--markdown');
const git = (...rest) => {
    try { return execFileSync('git', rest, { cwd: root, stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim(); } catch { return ''; }
};

const stored = JSON.parse(readFileSync(join(root, 'apple', 'components.catalog.json'), 'utf8')).components;
const current = buildCatalog().components;

// The screens each component appears in.
const screensOf = new Map();
for (const [id, entry] of Object.entries(current)) {
    if (entry.layer !== 'screen' || entry.status === 'web-only') continue;
    const seen = new Set();
    const visit = (child) => {
        if (seen.has(child) || !current[child]) return;
        seen.add(child);
        (screensOf.get(child) ?? screensOf.set(child, new Set()).get(child)).add(entry.route || id);
        current[child].imports.forEach(visit);
    };
    visit(id);
}

const cssOf = (web) => [...readFileSync(join(root, web), 'utf8').matchAll(/['"](\.[^'"]+\.module\.css)['"]/g)]
    .map(([, spec]) => join(web, '..', spec));
let changedFiles = null;
if (since) changedFiles = new Set(git('diff', '--name-only', `${since}...HEAD`).split('\n').filter(Boolean));

const stale = [];
const missing = [];
for (const [id, entry] of Object.entries(current)) {
    const before = stored[id];
    const files = [entry.web, ...cssOf(entry.web)];
    if (changedFiles && !files.some((file) => changedFiles.has(file))) continue;
    const verified = before?.verified;
    if (verified && verified.webHash !== entry.webHash) {
        const log = verified.commit ? git('log', '--oneline', '--no-merges', `${verified.commit}..HEAD`, '--', ...files) : '';
        stale.push({ id, entry, log: log ? log.split('\n') : [] });
    } else if ((!before || before.status === 'missing') && ['screen', 'overlay', 'primitive', 'composite'].includes(entry.layer)) {
        missing.push({ id, entry });
    }
}
// States the web has that the catalogue doesn't yet: what the iPhone hasn't been checked for.
const newStates = [];
for (const [id, entry] of Object.entries(current)) {
    const before = stored[id];
    if (!before || entry.status === 'web-only') continue;
    if (entry.states) {
        const known = new Set((before.states || []).map((state) => state.id));
        const added = entry.states.filter((state) => !known.has(state.id) && !state.decision);
        if (added.length) newStates.push({ id, entry, detail: added.map((state) => `${state.id} (${state.source})`) });
    } else if (entry.stateSummary && before.stateSummary && entry.stateSummary.total > before.stateSummary.total) {
        newStates.push({ id, entry, detail: [`${entry.stateSummary.total - before.stateSummary.total} more`] });
    }
}
// Components whose measured specs (tests/fixtures/component_specs.json) predate a web change.
const specsFile = join(root, 'tests', 'fixtures', 'component_specs.json');
const specSources = existsSync(specsFile) ? JSON.parse(readFileSync(specsFile, 'utf8')).sources : {};
const staleSpecs = Object.keys(specSources).filter((id) => !current[id] || specSourceHash(id, current) !== specSources[id]);
const orphaned = Object.entries(stored).filter(([id, entry]) => !current[id] && entry.native).map(([id, entry]) => ({ id, entry }));

const rank = (a, b) => (b.entry.usedBy - a.entry.usedBy) || a.id.localeCompare(b.id);
stale.sort(rank);
missing.sort(rank);
const where = (id) => [...(screensOf.get(id) || [])].sort().join(', ') || 'not on a phone screen';

const lines = [];
const heading = (text) => lines.push(markdown ? `### ${text}` : `\n${text}`);
if (since) lines.push(markdown ? `## iPhone parity: what this change puts behind` : `What changes since ${since} put the iPhone behind:`);
else lines.push(markdown ? '## Where the iPhone app is behind the web' : 'Where the iPhone app is behind the web:');
heading(`Stale: web changed since the iPhone matched it (${stale.length})`);
for (const { id, entry, log } of stale) {
    lines.push(`- ${markdown ? `\`${id}\`` : id} [${entry.layer}] → ${entry.native ?? 'no native type'} · on ${where(id)}`);
    for (const commit of log.slice(0, 5)) lines.push(`    ${commit}`);
}
heading(`Missing on iPhone (${missing.length})`);
const byLayer = Object.groupBy ? Object.groupBy(missing, ({ entry }) => entry.layer) : missing.reduce((groups, item) => {
    (groups[item.entry.layer] ??= []).push(item);
    return groups;
}, {});
for (const layer of ['screen', 'overlay', 'primitive', 'composite']) {
    const items = byLayer[layer] || [];
    if (!items.length) continue;
    lines.push(`  ${layer} (${items.length}): ${items.slice(0, markdown ? 40 : 1000).map(({ id, entry }) => `${id}${entry.usedBy > 2 ? ` ×${entry.usedBy}` : ''}`).join(', ')}`);
}
if (newStates.length) {
    heading(`New web states the iPhone hasn't been checked for (${newStates.length} components)`);
    for (const { id, entry, detail } of newStates) {
        lines.push(`- ${markdown ? `\`${id}\`` : id} → ${entry.native ?? entry.coveredBy ?? 'no native type'} · on ${where(id)}`);
        for (const state of detail.slice(0, 8)) lines.push(`    ${state}`);
    }
}
if (staleSpecs.length) {
    heading(`Specs to re-measure: the web changed since they were extracted (${staleSpecs.length})`);
    lines.push(`  ${staleSpecs.join(', ')}`);
    lines.push('  node client/scripts/extract-component-specs.mjs && node apple/scripts/generate-component-specs.mjs');
}
if (orphaned.length) {
    heading(`Orphaned: native types whose web component is gone (${orphaned.length})`);
    for (const { id, entry } of orphaned) lines.push(`- ${id} → ${entry.native}`);
}
const text = lines.join('\n');
console.log(text);
if (markdown && process.env.GITHUB_STEP_SUMMARY && existsSync(process.env.GITHUB_STEP_SUMMARY)) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${text}\n`);
