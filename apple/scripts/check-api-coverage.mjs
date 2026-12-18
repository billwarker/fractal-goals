#!/usr/bin/env node
// Every API route the web can call (docs/api/openapi.json) is called by the iPhone app too, or is declared
// web-only with a reason (planning/inheritance-and-flowtree-time-2026-12.md, Phase 0). A route counts as
// called when a string in apple/FractalKit/Sources spells its path: interpolations and path parameters
// both read as `{}`, so "\(rootId)/goals/\(goalId)/sequence" calls /api/{root_id}/goals/{goal_id}/sequence.
//
// apple/api-coverage.json holds `webOnly` (path → reason) and `baseline`: routes uncovered when the check
// began, which only shrinks. A new route the iPhone doesn't call fails until it does or is declared
// web-only. `--update-baseline` drops covered routes from the baseline (it never adds any).
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const COVERAGE = 'apple/api-coverage.json';

const normalizeRoute = (route) => route.replace(/^\/api\//, '').replace(/\{[^}]+\}/g, '{}');
const normalizeLiteral = (literal) => literal.split('?')[0].replace(/\\\([^)]*\)/g, '{}').replace(/^\/?(api\/)?/, '').replace(/\/$/, '');

const routes = Object.keys(JSON.parse(read('docs/api/openapi.json')).paths).map((route) => [route, normalizeRoute(route)]);
const routePatterns = new Set(routes.map(([, normalized]) => normalized));
const called = new Set();
// APIClient appends the path with `appending(path:)`, which escapes "?": a query in an API path literal sends
// the request to a path that doesn't exist. Queries go in `query:` (as CachedRead and APIClient.get take them).
const queryInPath = [];
const walk = (dir) => fs.readdirSync(path.join(root, dir)).forEach((name) => {
    const rel = path.join(dir, name);
    if (fs.statSync(path.join(root, rel)).isDirectory()) return walk(rel);
    if (!name.endsWith('.swift')) return;
    // String literals, interpolations included ("\(a)/b/\(c)").
    for (const [, literal] of read(rel).matchAll(/"((?:[^"\\\n]|\\.)*)"/g)) {
        if (literal.includes('/') || /^[a-z-]+$/.test(literal)) called.add(normalizeLiteral(literal));
        if (literal.includes('?') && !literal.startsWith('/') && routePatterns.has(normalizeLiteral(literal))) {
            queryInPath.push(`${rel}: "${literal}" puts its query in the path; pass it as \`query:\``);
        }
    }
});
walk('apple/FractalKit/Sources');

const coverage = fs.existsSync(path.join(root, COVERAGE)) ? JSON.parse(read(COVERAGE)) : { webOnly: {}, baseline: [] };
const problems = [...queryInPath];
const uncovered = routes.filter(([, normalized]) => !called.has(normalized)).map(([route]) => route);
const baseline = new Set(coverage.baseline);
for (const route of uncovered) {
    if (coverage.webOnly[route] || baseline.has(route)) continue;
    problems.push(`${route} is called by the web but not the iPhone app: call it from FractalKit, or declare it in ${COVERAGE} webOnly with a reason`);
}
for (const [route, reason] of Object.entries(coverage.webOnly)) {
    if (!routes.some(([candidate]) => candidate === route)) problems.push(`${COVERAGE}: webOnly ${route} no longer exists`);
    if (!reason) problems.push(`${COVERAGE}: webOnly ${route} needs a reason`);
}
const nowCovered = coverage.baseline.filter((route) => !uncovered.includes(route));
if (process.argv.includes('--update-baseline')) {
    coverage.baseline = coverage.baseline.filter((route) => uncovered.includes(route));
    fs.writeFileSync(path.join(root, COVERAGE), `${JSON.stringify(coverage, null, 2)}\n`);
    console.log(`Wrote ${COVERAGE}: ${coverage.baseline.length} baseline routes.`);
} else if (nowCovered.length) {
    console.log(`${nowCovered.length} baseline route${nowCovered.length === 1 ? ' is' : 's are'} called by the iPhone now: run with --update-baseline.`);
}

if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}
console.log(`API coverage: ${routes.length - uncovered.length} of ${routes.length} routes called by the iPhone app, ${Object.keys(coverage.webOnly).length} web-only, ${coverage.baseline.filter((route) => uncovered.includes(route)).length} in the baseline.`);
