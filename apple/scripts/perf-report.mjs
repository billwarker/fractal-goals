#!/usr/bin/env node
// Reads the speed tests' timing log (FractalAPI's Perf lines, plus PerformanceTests' phase lines) and checks
// apple/performance-budget.json: the median of each measure, and what the app read while idle.
//
//   node apple/scripts/perf-report.mjs <log> [--baseline]   (--baseline: report, don't fail)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const [logPath] = process.argv.slice(2).filter((arg) => !arg.startsWith('--'));
const baseline = process.argv.includes('--baseline');
const lines = fs.readFileSync(logPath, 'utf8').split('\n').filter(Boolean).map((line) => JSON.parse(line));
const { budgets } = JSON.parse(fs.readFileSync(path.join(root, 'apple/performance-budget.json'), 'utf8'));

const at = (detail) => lines.find((line) => line.name === 'phase' && line.detail === detail)?.at;
const median = (values) => {
    if (!values.length) return null;
    const sorted = [...values].sort((a, b) => a - b);
    const middle = Math.floor(sorted.length / 2);
    return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
};

/** A page's measure name: from its link (`/<root>/session/<id>` → `page:session`), or a header tab
 * switch (`switch/sessions` → `switch:sessions`). */
const pageName = (detail) => (detail.startsWith('switch/')
    ? `switch:${detail.slice('switch/'.length)}`
    : `page:${detail.split('/').filter(Boolean)[1] ?? detail}`);

const samples = {};
const add = (name, ms) => { (samples[name] ??= []).push(ms); };
const pagesFrom = at('pages');
for (const line of lines) {
    if (line.name === 'page' && pagesFrom && line.at >= pagesFrom) add(pageName(line.detail), line.ms);
    if (['goal-detail', 'select-activity', 'create-session'].includes(line.name)) add(line.name, line.ms);
}

const idleFrom = at('idle-start');
const idleTo = at('idle-end');
const idle = lines.filter((line) => line.name === 'mirror.fetch' && line.at >= idleFrom && line.at <= idleTo);
const measures = {
    ...Object.fromEntries(Object.entries(samples).map(([name, values]) => [name, median(values)])),
    'idle:fetch-ms': idle.reduce((sum, line) => sum + line.ms, 0),
    'idle:fetches': idle.length,
};
const firstSync = at('first-sync') && at('launch') ? at('first-sync') - at('launch') : null;
const syncs = lines.filter((line) => line.name === 'sync' && line.at > (at('first-sync') ?? 0)).map((line) => line.ms);
const fetchesByType = {};
for (const line of lines.filter((l) => l.name === 'mirror.fetch')) {
    const entry = (fetchesByType[line.detail] ??= { count: 0, ms: 0, rows: 0 });
    entry.count += 1;
    entry.ms += line.ms;
    entry.rows = Math.max(entry.rows, Number(line.note) || 0);
}

const rows = Object.keys({ ...budgets, ...measures }).map((name) => {
    const value = measures[name];
    const budget = budgets[name];
    const over = value != null && budget != null && value > budget;
    return { name, value, budget, over, samples: samples[name]?.length ?? (name.startsWith('idle') ? 1 : 0) };
});
console.log('Measure'.padEnd(18), 'Median'.padStart(9), 'Budget'.padStart(8), ' n');
for (const row of rows) {
    const value = row.value == null ? '—' : String(Math.round(row.value * 10) / 10);
    console.log(`${row.over ? '✗' : '✓'} ${row.name.padEnd(16)} ${value.padStart(9)} ${String(row.budget ?? '').padStart(8)} ${row.samples}`);
}
console.log(`\nFirst sign-in to the whole account on the phone: ${firstSync ? `${(firstSync / 1000).toFixed(1)}s` : '—'}`);
console.log(`Later syncs: ${syncs.length}, median ${median(syncs) ?? '—'}ms`);
console.log(`Idle ${(((idleTo ?? 0) - (idleFrom ?? 0)) / 1000).toFixed(0)}s: ${idle.length} reads of the phone's data, ${Math.round(measures['idle:fetch-ms'])}ms`);
console.log('\nReads of the phone\'s data, by type (count, total ms, most rows):');
for (const [type, entry] of Object.entries(fetchesByType).sort((a, b) => b[1].ms - a[1].ms).slice(0, 12)) {
    console.log(`  ${type.padEnd(20)} ${String(entry.count).padStart(6)} ${String(Math.round(entry.ms)).padStart(8)}ms ${String(entry.rows).padStart(7)}`);
}
const out = path.join(root, 'apple/.build/perf/results.json');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, `${JSON.stringify({ measures, firstSyncMs: firstSync, fetchesByType }, null, 2)}\n`);
if (!baseline && rows.some((row) => row.over)) process.exit(1);
