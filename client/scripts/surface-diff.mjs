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
// A part (a heading, button, field or toggle inside the surface) may sit this far from the web's: text and
// control boxes differ a little between Chrome and UIKit even when the layout matches.
const PART_TOLERANCE = 4;

// Declared differences (apple/parity-deviations.json): parts that are an iPhone affordance or an approved deviation.
const DEVIATIONS = JSON.parse(fs.readFileSync(path.join(root, 'apple/parity-deviations.json'), 'utf8')).parts;

/** The surface's parts on both sides, matched in order by kind and name; declared differences set aside. */
function compareParts(id, web = [], native = []) {
    // Names compared as words: the app joins a control's texts with commas, the web with spaces, and either may
    // carry a description after the name ("Activity, Create a reusable…" against "Activity").
    const words = (part) => part.name.toLowerCase().replace(/[^\p{L}\p{N}+#]+/gu, ' ').trim();
    const key = (part) => `${part.kind}:${words(part)}`;
    // A web <select> is a menu button in the app.
    const kinds = (a, b) => a.kind === b.kind || [a.kind, b.kind].includes('picker') && [a.kind, b.kind].some((kind) => ['button', 'field'].includes(kind));
    const same = (a, b) => {
        if (!kinds(a, b)) return false;
        const [x, y] = [words(a), words(b)];
        return x === y || (x && y && (x.startsWith(`${y} `) || y.startsWith(`${x} `)));
    };
    const unmatched = [...native];
    const missing = [];
    const moved = [];
    for (const part of web) {
        let index = unmatched.findIndex((other) => key(other) === key(part) || kinds(other, part) && words(other) === words(part));
        if (index < 0) index = unmatched.findIndex((other) => same(other, part));
        if (index < 0) {
            missing.push(key(part));
            continue;
        }
        const [match] = unmatched.splice(index, 1);
        // A heading's box on the web spans its block; the app's hugs its text: its width says nothing.
        const delta = ['x', 'y', 'width', 'height'].map((side) => (side === 'width' && part.kind === 'heading' ? 0
            : Math.round((match[side] - part[side]) * 10) / 10));
        if (delta.some((value) => Math.abs(value) > PART_TOLERANCE)) moved.push(`${key(part)} (${delta.map((v) => (v > 0 ? `+${v}` : v)).join(',')})`);
    }
    const declared = DEVIATIONS.filter((entry) => entry.recipes.some((pattern) => new RegExp(pattern).test(id)));
    const covered = (part, side) => declared.some((entry) => (entry[side] ?? []).some((pattern) => new RegExp(pattern).test(part)));
    const extra = unmatched.map(key);
    const set = [...missing.filter((part) => covered(part, 'missing')), ...extra.filter((part) => covered(part, 'extra'))];
    return {
        missing: missing.filter((part) => !covered(part, 'missing')),
        extra: extra.filter((part) => !covered(part, 'extra')),
        moved, declared: set,
        passes: missing.every((part) => covered(part, 'missing')) && extra.every((part) => covered(part, 'extra')) && !moved.length,
    };
}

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
            height: Math.round((n.height - (Math.abs(w.y + w.height - webHeight) <= 1 ? safeBottom : 0) - w.height) * 10) / 10,
        };
        const passes = Object.values(delta).every((value) => Math.abs(value) <= TOLERANCE);
        const parts = w.parts && n.parts ? compareParts(id, w.parts, n.parts) : null;
        entry[theme] = { web: { x: w.x, y: w.y, width: w.width, height: w.height }, delta, passes, parts };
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
// What each surface holds (light: the parts don't change with the theme).
const contents = Object.entries(report).filter(([, entry]) => entry.light?.parts);
const holding = contents.filter(([, entry]) => entry.light.parts.passes).length;
if (contents.length) {
    console.log(`${holding} of ${contents.length} surfaces hold the same headings, buttons, fields and toggles as on the web (within ${PART_TOLERANCE}pt).`);
    for (const [id, entry] of contents) {
        const { missing, extra, moved, passes } = entry.light.parts;
        if (passes) continue;
        const said = [missing.length && `missing ${missing.join('; ')}`, extra.length && `extra ${extra.join('; ')}`, moved.length && `moved ${moved.join('; ')}`];
        console.log(`  ✗ ${id}: ${said.filter(Boolean).join(' | ')}`);
    }
}

// --checklist <file>: the gaps as a to-do list by screen (the recipe id's first part), for whoever fixes them.
const checklistPath = option('--checklist', null);
if (checklistPath) {
    const screens = {};
    for (const [id, entry] of Object.entries(report)) {
        const lines = [];
        for (const theme of ['light', 'dark']) {
            const result = entry[theme];
            if (!result || result.passes) continue;
            lines.push(`  - [ ] frame (${theme}): ${result.error ?? Object.entries(result.delta).map(([key, value]) => `${key} ${value > 0 ? '+' : ''}${value}`).join(', ')}`);
        }
        const parts = entry.light?.parts;
        if (parts && !parts.passes) {
            for (const part of parts.missing) lines.push(`  - [ ] missing ${part}`);
            for (const part of parts.extra) lines.push(`  - [ ] extra ${part}`);
            for (const part of parts.moved) lines.push(`  - [ ] moved ${part}`);
        }
        if (lines.length) (screens[id.split('.')[0]] ??= []).push(`- \`${id}\` (${entry.component})`, ...lines);
    }
    const body = Object.entries(screens).sort(([a], [b]) => a.localeCompare(b))
        .map(([screen, lines]) => `## ${screen}\n\n${lines.join('\n')}\n`).join('\n');
    fs.writeFileSync(checklistPath, `# Overlay parity checklist (${device.name}, ${new Date().toISOString().slice(0, 10)})\n\n`
        + `Frames: ${matching} of ${total}. Contents: ${holding} of ${contents.length}. From client/scripts/surface-diff.mjs.\n\n${body}`);
    console.log(`Wrote ${checklistPath}.`);
}

