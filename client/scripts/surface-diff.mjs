#!/usr/bin/env node
// Compares the surfaces the recipes open (tests/fixtures/surface_recipes.json) on mobile web and in the
// app: where each panel sits and its size, in light and dark. The web runs in the app's safe area, so the
// app's frames are taken from below its top inset, and a sheet's from above the home indicator. A surface
// matches when every edge is within 2pt.
//
//   node scripts/surface-diff.mjs [--web <dir>] [--native <dir>] [--safe-top 62] [--only <id,…>]
import fs from 'node:fs';
import path from 'node:path';

import { root } from './catalog-components.mjs';
import { resolveDevice } from './lib/parityDevices.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const webDir = path.resolve(option('--web', path.join(root, 'apple/.build/recipes/web')));
const nativeDir = path.resolve(option('--native', path.join(root, 'apple/.build/recipes/native')));
const device = resolveDevice(option('--device', null));
const safeTop = Number(option('--safe-top', device.safeTop));
// A surface along the bottom (a sheet) runs on under the home indicator in the app; the web's viewport stops above it.
const safeBottom = Number(option('--safe-bottom', device.safeBottom));
const webHeight = Number(option('--web-height', device.webHeight));
const TOLERANCE = 2;

// Only the recipes the file still has (and of those, --only's).
const only = option('--only', null)?.split(',');
const current = new Set(JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/surface_recipes.json'), 'utf8')).recipes
    .map(({ id }) => id).filter((id) => !only || only.includes(id)));
const web = Object.fromEntries(Object.entries(JSON.parse(fs.readFileSync(path.join(webDir, 'results.json'), 'utf8'))).filter(([id]) => current.has(id)));
const report = {};
let matching = 0;
let total = 0;
for (const theme of ['light', 'dark']) {
    const nativeFile = path.join(nativeDir, theme, 'results.json');
    if (!fs.existsSync(nativeFile)) continue;
    const native = JSON.parse(fs.readFileSync(nativeFile, 'utf8'));
    for (const [id, result] of Object.entries(web)) {
        const w = result[theme];
        const n = native[id];
        const entry = (report[id] ??= { component: result.component, surface: result.surface });
        if (!w || w.error || !n || n.error) {
            entry[theme] = { error: w?.error ?? n?.error ?? 'not captured' };
            total += 1;
            continue;
        }
        const delta = {
            x: Math.round((n.x - w.x) * 10) / 10,
            y: Math.round((n.y - safeTop - w.y) * 10) / 10,
            width: Math.round((n.width - w.width) * 10) / 10,
            height: Math.round((n.height - (w.y + w.height >= webHeight - 1 ? safeBottom : 0) - w.height) * 10) / 10,
        };
        const passes = Object.values(delta).every((value) => Math.abs(value) <= TOLERANCE);
        entry[theme] = { web: { x: w.x, y: w.y, width: w.width, height: w.height }, delta, passes };
        total += 1;
        if (passes) matching += 1;
    }
}
fs.writeFileSync(path.join(nativeDir, '..', 'surfaces.json'), `${JSON.stringify(report, null, 2)}\n`);
console.log(`[${device.name} ${device.width}×${device.height}] ${matching} of ${total} surfaces (recipe × theme) sit and size as on the web (within ${TOLERANCE}pt).`);
for (const [id, entry] of Object.entries(report)) {
    for (const theme of ['light', 'dark']) {
        const result = entry[theme];
        if (!result || result.passes) continue;
        console.log(`  ✗ ${id} (${theme}): ${result.error ?? Object.entries(result.delta).map(([key, value]) => `${key} ${value > 0 ? '+' : ''}${value}`).join(', ')}`);
    }
}
