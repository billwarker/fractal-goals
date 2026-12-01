#!/usr/bin/env node
// Runs only the parity checks a change can affect (planning/iphone-parity-phase-2-2026-11-30.md W1.1). The
// changed files (against HEAD, or --since <ref>, plus untracked ones) map through the catalogue to
// components: a web file by its path (a CSS module by its component), a native file by the catalogue's
// `native` and the file's `/// @web` markers. Everything that imports an affected component is affected too.
// Their gallery specimens and surface recipes are what this prints, and with --run, captures and diffs.
// Tokens, shared CSS and the generated specs affect everything.
//
//   node scripts/parity-affected.mjs [--since <ref> | --files <path,…>] [--run] [--full]
//     --run    capture and diff the affected recipes (one device, light) and specimens
//     --full   both themes, and the recipes again on the 390pt device (iPhone 16e)
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

import { CATALOG, root } from './catalog-components.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const since = option('--since', 'HEAD');
const git = (...command) => execFileSync('git', command, { cwd: root, encoding: 'utf8' }).split('\n').filter(Boolean);
const listed = option('--files', null)?.split(',');
const changed = listed ?? [...new Set([...git('diff', '--name-only', since), ...git('ls-files', '--others', '--exclude-standard')])];

const { components } = JSON.parse(fs.readFileSync(CATALOG, 'utf8'));
const { recipes } = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/surface_recipes.json'), 'utf8'));
const NATIVE_ROOT = 'apple/FractalKit/Sources/';

/** Files whose change can move any surface: the tokens, the global stylesheets, the generated specs. */
const EVERYTHING = [
    /^client\/src\/[^/]+\.css$/,
    /^client\/src\/design-tokens\.css$/,
    /^apple\/FractalKit\/Sources\/FractalDesign\//,
    /^tests\/fixtures\/component_specs\.json$/,
];

const byWeb = new Map(Object.entries(components).map(([id, entry]) => [entry.web, id]));
const byNative = new Map();
for (const [id, entry] of Object.entries(components)) {
    const file = entry.native && `${NATIVE_ROOT}${entry.native.split('#')[0]}`;
    if (file) byNative.set(file, [...(byNative.get(file) ?? []), id]);
}
const importers = new Map();
for (const [id, entry] of Object.entries(components)) {
    for (const used of entry.imports ?? []) importers.set(used, [...(importers.get(used) ?? []), id]);
}

/** The components one changed file touches directly. */
function touched(file) {
    if (file.startsWith('client/src/')) {
        const jsx = file.replace(/\.module\.css$/, '.jsx').replace(/\.css$/, '.jsx');
        return [byWeb.get(file), byWeb.get(jsx)].filter(Boolean);
    }
    if (file.startsWith(NATIVE_ROOT) && file.endsWith('.swift')) {
        const full = path.join(root, file);
        const markers = fs.existsSync(full) ? [...fs.readFileSync(full, 'utf8').matchAll(/@web\s+(\S+)/g)].map(([, id]) => id) : [];
        return [...(byNative.get(file) ?? []), ...markers].filter((id) => components[id]);
    }
    return [];
}

const everything = changed.some((file) => EVERYTHING.some((pattern) => pattern.test(file)));
const direct = new Set(changed.flatMap(touched));
// Up the import graph: a change to a component shows wherever it is used.
const affected = new Set(everything ? Object.keys(components) : direct);
for (const queue = [...affected]; queue.length;) {
    for (const user of importers.get(queue.pop()) ?? []) {
        if (!affected.has(user)) {
            affected.add(user);
            queue.push(user);
        }
    }
}
// The UI-test runner and the app's test hooks change how every recipe runs.
const runners = changed.some((file) => /SurfaceRecipeTests|UITestSession|UITestControl|surface-recipes\.mjs|surface_recipes\.json/.test(file));
const recipeIds = recipes
    .filter((recipe) => runners || affected.has(recipe.component)
        || [...affected].some((id) => components[id].recipes?.includes(recipe.id)))
    .map((recipe) => recipe.id);
const specimens = [...affected].flatMap((id) => components[id].gallery ?? []);

console.log(`${changed.length} changed files${everything ? ' (including tokens or shared styles: everything)' : ''} → ${direct.size} components directly, ${affected.size} with their users.`);
console.log(`Recipes (${recipeIds.length}): ${recipeIds.join(', ') || 'none'}`);
console.log(`Gallery specimens (${specimens.length})${specimens.length > 12 ? '' : `: ${specimens.join(', ') || 'none'}`}`);

if (args.includes('--run')) {
    const full = args.includes('--full');
    const client = path.join(root, 'client');
    const run = (command, commandArgs, env = {}) => execFileSync(command, commandArgs, { cwd: client, stdio: 'inherit', env: { ...process.env, ...env } });
    if (recipeIds.length) {
        const only = recipeIds.join(',');
        const devices = full ? ['iPhone 17 Pro', 'iPhone 16e'] : ['iPhone 17 Pro'];
        for (const device of devices) {
            const env = { PARITY_DEVICE: device, RECIPES_ONLY: only, RECIPES_THEMES: full ? 'light,dark' : 'light' };
            run('node', ['scripts/surface-recipes.mjs', '--only', only], env);
            run('../apple/scripts/surface-capture.sh', [], env);
            run('node', ['scripts/surface-diff.mjs', '--only', only], env);
        }
    }
    if (specimens.length) {
        run('node', ['scripts/extract-component-specs.mjs', '--check', '--shots', '../apple/.build/gallery/web']);
        run('../apple/scripts/gallery-capture.sh', []);
        run('node', ['scripts/component-diff.mjs', '--only', specimens.join(',')]);
    }
}
