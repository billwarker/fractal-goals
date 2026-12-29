#!/usr/bin/env node
/**
 * Fails when a file under client/src can't be reached from src/main.jsx, so code nobody runs doesn't pile up
 * (and doesn't create iPhone parity work). Tests, the component gallery and type declarations don't count as use.
 *
 *   npm run check:unused
 */
import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const CLIENT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const SRC = join(CLIENT, 'src');

// Unreachable on purpose. Remove an entry once its file is used or deleted.
export const KEPT = new Map([
    ['src/components/analytics/AnnotationLayer.jsx', 'Chart annotations are planned work'],
    ['src/components/analytics/AnnotationModal.jsx', 'Chart annotations are planned work'],
    ['src/components/atoms/LinkIcon.jsx', 'Measured for the iPhone icon set'],
    ['src/components/atoms/PlusIcon.jsx', 'Measured for the iPhone icon set'],
    ['src/components/atoms/Radio.jsx', 'Measured for the iPhone radio button'],
    ['src/components/common/SessionTemplateTypePill.jsx', 'Measured for the iPhone badge'],
    ['src/offline/outboxTypes.js', 'Type definitions, imported from JSDoc comments'],
    ['src/offline/serverContract.json', 'Read by scripts/offline-cache-version.mjs'],
]);

const SUFFIXES = ['', '.js', '.jsx', '.json', '/index.js', '/index.jsx'];
const IMPORTS = /(?:\bfrom\s*|\bimport\s*\(\s*|\bimport\s+|\bnew URL\(\s*)['"]([^'"]+)['"]/g;
const CSS_IMPORTS = /(?:@import\s+(?:url\()?|composes:[^;]*from\s+)['"]([^'"]+)/g;
const isIgnored = (file) => /(?:^|\/)(?:__tests__|test|gallery)\/|\.test\.[jt]sx?$|\.d\.ts$|\.md$/.test(file);

/** Files not reachable from `entries`. `sources` maps each path to its text. */
export function unreachable(sources, entries) {
    const target = (from, spec) => {
        if (!spec.startsWith('.')) return null;
        const base = join(dirname(from), spec.split('?')[0]);
        return SUFFIXES.map((suffix) => base + suffix).find((path) => sources.has(path)) ?? null;
    };
    const seen = new Set();
    const queue = [...entries];
    while (queue.length) {
        const file = queue.pop();
        if (!file || seen.has(file)) continue;
        seen.add(file);
        const css = file.endsWith('.css');
        const code = sources.get(file).replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');
        for (const [, spec] of code.matchAll(css ? CSS_IMPORTS : IMPORTS)) queue.push(target(file, spec));
    }
    return [...sources.keys()].filter((file) => !seen.has(file)).sort();
}

function main() {
    const walk = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((entry) => (
        entry.isDirectory() ? walk(join(dir, entry.name)) : [relative(CLIENT, join(dir, entry.name))]));
    const files = walk(SRC).filter((file) => !isIgnored(file));
    const sources = new Map(files.map((file) => [file, /\.(jsx?|css|json)$/.test(file) ? readFileSync(join(CLIENT, file), 'utf8') : '']));
    // What a kept file imports is kept with it.
    const unused = unreachable(sources, ['src/main.jsx', ...[...KEPT.keys()].filter((file) => sources.has(file))]);
    const reached = new Set(unreachable(sources, ['src/main.jsx']));
    const stale = [...KEPT.keys()].filter((file) => !reached.has(file));

    for (const file of unused) console.error(`[unused-modules] Nothing the app runs imports ${file}. Delete it with its tests, or import it.`);
    for (const file of stale) console.error(`[unused-modules] ${file} is now used or gone: remove it from KEPT in scripts/check-unused-modules.mjs.`);
    if (unused.length || stale.length) process.exit(1);
    console.log('[unused-modules] Passed');
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
