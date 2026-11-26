#!/usr/bin/env node
// Holds apple/PARITY.md to the web app: every route and visual-sweep surface classified, nothing
// classified that no longer exists, and no screen called native with a feature still unticked.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

const routes = new Set([...read('client/src/FractalRoutes.jsx').matchAll(/<Route path="([^"*]+)"/g)].map((m) => m[1]));
const surfaces = new Set([...read('client/e2e/sweep/manifest.js').matchAll(/\bid: '([a-z0-9-]+)'/g)].map((m) => m[1]));
const parity = read('apple/PARITY.md');
const STATUSES = new Set(['native', 'in progress', 'web', 'web only']);

function table(heading) {
    const section = parity.split(/^## /m).find((part) => part.startsWith(heading)) ?? '';
    return new Map([...section.matchAll(/^\| `([^`]+)` \| ([^|]+?) \| ([^|]+?) \|$/gm)].map((m) => [m[1], { status: m[2], screen: m[3] }]));
}

function screens() {
    const section = parity.split(/^## Screens/m)[1] ?? '';
    return new Map(section.split(/^### /m).slice(1).map((part) => {
        const [title, ...lines] = part.split('\n');
        return [title.trim(), lines.filter((line) => /^- \[ \]/.test(line)).map((line) => line.slice(6))];
    }));
}

const problems = [];
const check = (kind, expected, rows) => {
    for (const name of expected) if (!rows.has(name)) problems.push(`${kind} ${name} has no row in apple/PARITY.md`);
    for (const [name, { status }] of rows) {
        if (!expected.has(name)) problems.push(`${kind} ${name} is in apple/PARITY.md but no longer in the web app`);
        if (!STATUSES.has(status)) problems.push(`${kind} ${name} has an unknown status: ${status}`);
    }
};
const routeRows = table('Routes');
const surfaceRows = table('Surfaces');
check('Route', routes, routeRows);
check('Surface', surfaces, surfaceRows);

const features = screens();
for (const [name, { status, screen }] of [...routeRows, ...surfaceRows]) {
    if (status !== 'native' && status !== 'in progress') continue;
    if (!features.has(screen)) problems.push(`${name} is ${status}, but there is no "### ${screen}" feature list`);
    else if (status === 'native' && features.get(screen).length) {
        problems.push(`${name} is native, but ${screen} still lacks: ${features.get(screen).join('; ')}`);
    }
}

if (problems.length) {
    console.error(problems.join('\n'));
    process.exit(1);
}
console.log(`iPhone parity: ${routeRows.size} routes and ${surfaceRows.size} surfaces classified.`);
