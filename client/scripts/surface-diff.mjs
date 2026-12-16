#!/usr/bin/env node
// Compares the surfaces the recipes open (tests/fixtures/surface_recipes.json) on mobile web and in the
// app: where each panel sits and its size, in light and dark. The web runs in the app's safe area, so the
// app's frames are taken from below its top inset, and a sheet's from above the home indicator. A surface
// matches when every edge is within 2pt, and what it holds when each part is there, in place, and painted
// as the web's (lib/paint.mjs: its fill and its ink, so a hidden label or a missing highlight shows).
// Each surface's pixels are scored too; with its paint differences, a ratchet (apple/surface-scores.json):
// a run fails when a score drops or paint differences grow. `--update` records the run.
//
//   node scripts/surface-diff.mjs [--web <dir>] [--native <dir>] [--safe-top 62] [--only <id,…>] [--update]
import fs from 'node:fs';
import path from 'node:path';

import { root } from './catalog-components.mjs';
import { paintDifference, paintOf, pixelScore, readPng } from './lib/paint.mjs';
import { resolveDevice } from './lib/parityDevices.mjs';
import { fileName } from './surface-recipes.mjs';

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
function compareParts(id, web = [], native = [], images = null, messages = { web: [], native: null }) {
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
    const painted = [];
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
        else if (images) {
            // In place: is it painted as the web's? (A part that moved is reported as moved; its paint would only
            // repeat that.)
            const difference = paintDifference(paintOf(images.web, part, images.webScale), paintOf(images.native, match, images.nativeScale));
            if (difference) painted.push(`${key(part)}: ${difference}`);
        }
    }
    // Each message the web announces is said on the iPhone too (its words, anywhere in the surface).
    if (messages.native) {
        const said = messages.native.map((text) => ` ${text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim()} `).join('|');
        for (const message of messages.web) {
            const wanted = message.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
            if (wanted && !said.includes(` ${wanted} `) && !said.includes(wanted)) missing.push(`message:${wanted.slice(0, 80)}`);
        }
    }
    const declared = DEVIATIONS.filter((entry) => entry.recipes.some((pattern) => [id, id.split('#')[0]].some((key) => new RegExp(pattern).test(key))));
    const covered = (part, side) => declared.some((entry) => (entry[side] ?? []).some((pattern) => new RegExp(pattern).test(part)));
    const extra = unmatched.map(key);
    // A part an affordance pushes along (a row only the app has) is declared as moved.
    const shifted = moved.filter((part) => covered(part.split(' (')[0], 'moved'));
    const set = [...missing.filter((part) => covered(part, 'missing')), ...extra.filter((part) => covered(part, 'extra')), ...shifted];
    const stillMoved = moved.filter((part) => !shifted.includes(part));
    // Paint chosen at random on each side (a new fractal's level colours) can't match; declared as such.
    const randomPaint = painted.filter((part) => covered(part.split(': ')[0], 'painted'));
    painted.splice(0, painted.length, ...painted.filter((part) => !randomPaint.includes(part)));
    set.push(...randomPaint);
    return {
        missing: missing.filter((part) => !covered(part, 'missing')),
        extra: extra.filter((part) => !covered(part, 'extra')),
        moved: stillMoved, painted, declared: set,
        passes: missing.every((part) => covered(part, 'missing')) && extra.every((part) => covered(part, 'extra')) && !stillMoved.length && !painted.length,
    };
}

// Only the recipes the file still has (and of those, --only's).
const only = option('--only', null)?.split(',');
const current = new Set(JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/surface_recipes.json'), 'utf8')).recipes
    .map(({ id }) => id).filter((id) => !only || only.includes(id)));
// A checkpoint's result (`<id>#<checkpoint>`) belongs to its recipe.
const web = Object.fromEntries(Object.entries(JSON.parse(fs.readFileSync(path.join(webDir, 'results.json'), 'utf8'))).filter(([id]) => current.has(id.split('#')[0])));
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
            // A page is the safe area on both sides; a sheet at the bottom runs on under the home indicator.
            height: Math.round((n.height - (result.surface !== 'page' && Math.abs(w.y + w.height - webHeight) <= 1 ? safeBottom : 0) - w.height) * 10) / 10,
        };
        const passes = Object.values(delta).every((value) => Math.abs(value) <= TOLERANCE);
        // The two captures of the surface itself, for its pixels and its parts' paint.
        const [webShot, nativeShot] = [path.join(webDir, theme, `${fileName(id)}.png`), path.join(nativeDir, theme, `${fileName(id)}.png`)];
        const shots = fs.existsSync(webShot) && fs.existsSync(nativeShot);
        const images = shots ? { web: readPng(webShot), native: readPng(nativeShot) } : null;
        if (images) Object.assign(images, { webScale: images.web.width / w.width, nativeScale: images.native.width / n.width });
        const parts = w.parts && n.parts ? compareParts(id, w.parts, n.parts, images, { web: w.messages ?? [], native: n.texts ?? null }) : null;
        const score = shots ? Math.round(pixelScore(webShot, nativeShot, path.join(nativeDir, '..', 'surface-diff', theme, `${fileName(id)}.png`)) * 1000) / 1000 : null;
        entry[theme] = { web: { x: w.x, y: w.y, width: w.width, height: w.height }, delta, passes, parts, score };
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
// What each surface holds (light: the parts don't change with the theme; their paint does, so dark's too).
const contents = Object.entries(report).filter(([, entry]) => entry.light?.parts);
const holding = contents.filter(([, entry]) => entry.light.parts.passes).length;
if (contents.length) {
    console.log(`${holding} of ${contents.length} surfaces hold the same headings, buttons, fields and toggles as on the web, painted the same (within ${PART_TOLERANCE}pt).`);
    for (const [id, entry] of contents) {
        const { missing, extra, moved, passes } = entry.light.parts;
        const painted = ['light', 'dark'].flatMap((theme) => (entry[theme]?.parts?.painted ?? []).map((part) => `${part} (${theme})`));
        if (passes && !painted.length) continue;
        const said = [missing.length && `missing ${missing.join('; ')}`, extra.length && `extra ${extra.join('; ')}`, moved.length && `moved ${moved.join('; ')}`,
            painted.length && `painted ${painted.join('; ')}`];
        console.log(`  ✗ ${id}: ${said.filter(Boolean).join(' | ')}`);
    }
}

// The ratchet: each surface's pixels, and how many of its parts are painted differently, in each theme.
const SCORES = path.join(root, 'apple/surface-scores.json');
// Above the run-to-run noise CI's simulator shows on unchanged surfaces (up to 0.009).
const SLACK = 0.012;
// Per device: a surface's pixels differ with the screen it's drawn on.
const scoresFile = fs.existsSync(SCORES) ? JSON.parse(fs.readFileSync(SCORES, 'utf8')) : { devices: {} };
const recorded = scoresFile.devices[device.name] ?? {};
const measured = Object.fromEntries(Object.entries(report).map(([id, entry]) => [id, Object.fromEntries(['light', 'dark']
    .filter((theme) => entry[theme]?.score != null)
    .map((theme) => [theme, { score: entry[theme].score, painted: entry[theme].parts?.painted.length ?? 0 }]))]));
const drops = [];
for (const [id, themes] of Object.entries(measured)) {
    for (const [theme, now] of Object.entries(themes)) {
        const before = recorded[id]?.[theme];
        if (!before) continue;
        if (now.score < before.score - SLACK) drops.push(`${id} (${theme}): pixels ${before.score} → ${now.score}`);
        if (now.painted > before.painted) drops.push(`${id} (${theme}): parts painted differently ${before.painted} → ${now.painted}`);
    }
}
if (args.includes('--update')) {
    const surfaces = { ...recorded };
    for (const [id, themes] of Object.entries(measured)) if (Object.keys(themes).length) surfaces[id] = { ...surfaces[id], ...themes };
    fs.writeFileSync(SCORES, `${JSON.stringify({
        about: 'Surface pixel scores and paint differences against the web, by device (client/scripts/surface-diff.mjs). A ratchet: scores only rise, paint differences only fall.',
        devices: { ...scoresFile.devices, [device.name]: Object.fromEntries(Object.keys(surfaces).sort().map((id) => [id, surfaces[id]])) },
    }, null, 2)}\n`);
    console.log(`Recorded ${Object.keys(measured).length} surfaces for ${device.name} in apple/surface-scores.json.`);
} else if (drops.length) {
    console.error(`Worse than recorded:\n${drops.map((drop) => `  ✗ ${drop}`).join('\n')}`);
    process.exitCode = 1;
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
            for (const part of parts.painted) lines.push(`  - [ ] painted ${part}`);
        }
        if (lines.length) (screens[id.split('.')[0]] ??= []).push(`- \`${id}\` (${entry.component})`, ...lines);
    }
    const body = Object.entries(screens).sort(([a], [b]) => a.localeCompare(b))
        .map(([screen, lines]) => `## ${screen}\n\n${lines.join('\n')}\n`).join('\n');
    fs.writeFileSync(checklistPath, `# Overlay parity checklist (${device.name}, ${new Date().toISOString().slice(0, 10)})\n\n`
        + `Frames: ${matching} of ${total}. Contents: ${holding} of ${contents.length}. From client/scripts/surface-diff.mjs.\n\n${body}`);
    console.log(`Wrote ${checklistPath}.`);
}

