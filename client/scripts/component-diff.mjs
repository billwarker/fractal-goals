#!/usr/bin/env node
// Compares the iPhone component gallery with the web's, specimen by specimen, in light and dark
// (planning/iphone-component-parity-system-2026-11-30.md §4):
//   geometry  the web's measured box (tests/fixtures/component_specs.json) against the iPhone's size;
//   pixels    the two 3× captures, scored 0–1 by pixelmatch over the larger of the two.
// Scores are a ratchet (apple/component-scores.json): a run fails if any specimen's score drops, or its
// size drifts from the web's, below what's recorded. `--update` records the run, and stamps a component
// `matched` and `verified` in the catalogue once every one of its specimens passes.
//
//   npm run parity:diff                 capture both galleries, then compare
//   node scripts/component-diff.mjs [--web <dir>] [--native <dir>] [--only <id,…>] [--update]
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

import pixelmatch from 'pixelmatch';
import { PNG } from 'pngjs';

import { CATALOG, root } from './catalog-components.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const webDir = path.resolve(option('--web', path.join(root, 'apple/.build/gallery/web')));
const nativeDir = path.resolve(option('--native', path.join(root, 'apple/.build/gallery/native')));
const outDir = path.resolve(option('--out', path.join(root, 'apple/.build/gallery/diff')));
const only = option('--only', null)?.split(',');
const update = args.includes('--update');
const SCORES = path.join(root, 'apple/component-scores.json');
const THEMES = ['light', 'dark'];
// What counts as matching: within a point of the web's size, and this much of the picture the same.
const GEOMETRY_TOLERANCE = 1;
const PIXEL_THRESHOLD = 0.93;
// Run-to-run noise allowed before a lower score counts as a drop.
const SLACK = 0.005;

const { specimens } = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/component_specs.json'), 'utf8'));
const nativeSizes = JSON.parse(fs.readFileSync(path.join(nativeDir, 'sizes.json'), 'utf8'));
const recorded = fs.existsSync(SCORES) ? JSON.parse(fs.readFileSync(SCORES, 'utf8')).specimens : {};

/** Both images on one canvas the larger of the two, top-left aligned; what only one covers counts as different. */
function compare(webFile, nativeFile, diffFile) {
    const web = PNG.sync.read(fs.readFileSync(webFile));
    const native = PNG.sync.read(fs.readFileSync(nativeFile));
    const width = Math.max(web.width, native.width);
    const height = Math.max(web.height, native.height);
    const place = (image) => {
        const canvas = new PNG({ width, height });
        canvas.data.fill(0);
        PNG.bitblt(image, canvas, 0, 0, image.width, image.height, 0, 0);
        return canvas;
    };
    const [a, b] = [place(web), place(native)];
    const diff = new PNG({ width, height });
    const different = pixelmatch(a.data, b.data, diff.data, width, height, { threshold: 0.15, includeAA: false, alpha: 0.2 });
    // Web | iPhone | difference, for the report.
    const strip = new PNG({ width: width * 3 + 24, height });
    strip.data.fill(255);
    PNG.bitblt(a, strip, 0, 0, width, height, 0, 0);
    PNG.bitblt(b, strip, 0, 0, width, height, width + 12, 0);
    PNG.bitblt(diff, strip, 0, 0, width, height, width * 2 + 24, 0);
    fs.mkdirSync(path.dirname(diffFile), { recursive: true });
    fs.writeFileSync(diffFile, PNG.sync.write(strip));
    return 1 - different / (width * height);
}

const round = (value, places = 3) => Math.round(value * 10 ** places) / 10 ** places;
const results = {};
for (const [id, spec] of Object.entries(specimens)) {
    if (only && !only.includes(id)) continue;
    if (!nativeSizes[id]) continue;
    const result = { component: spec.component };
    for (const theme of THEMES) {
        const [width, height] = nativeSizes[id][theme];
        const webFile = path.join(webDir, theme, `${id}.png`);
        const nativeFile = path.join(nativeDir, theme, `${id}.png`);
        if (!fs.existsSync(webFile)) throw new Error(`No web capture ${webFile}: run npm run parity:diff`);
        result[theme] = {
            score: round(compare(webFile, nativeFile, path.join(outDir, theme, `${id}.png`))),
            dw: round(width - spec.root.width, 2),
            dh: round(height - spec.root.height, 2),
        };
    }
    result.passes = THEMES.every((theme) => result[theme].score >= PIXEL_THRESHOLD
        && Math.abs(result[theme].dw) <= GEOMETRY_TOLERANCE && Math.abs(result[theme].dh) <= GEOMETRY_TOLERANCE);
    results[id] = result;
}

// The ratchet.
const problems = [];
for (const [id, before] of Object.entries(recorded)) {
    if (only && !only.includes(id)) continue;
    const now = results[id];
    if (!now) { problems.push(`${id}: the iPhone gallery no longer has it`); continue; }
    for (const theme of THEMES) {
        if (now[theme].score < before[theme].score - SLACK) problems.push(`${id} (${theme}): pixels ${before[theme].score} → ${now[theme].score}`);
        for (const axis of ['dw', 'dh']) {
            const was = Math.max(GEOMETRY_TOLERANCE, Math.abs(before[theme][axis]));
            if (Math.abs(now[theme][axis]) > was + 0.01) problems.push(`${id} (${theme}): ${axis === 'dw' ? 'width' : 'height'} off the web's by ${now[theme][axis]}pt (was ${before[theme][axis]})`);
        }
    }
}

const ids = Object.keys(results).sort();
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, 'report.json'), `${JSON.stringify({ threshold: PIXEL_THRESHOLD, tolerance: GEOMETRY_TOLERANCE, results }, null, 2)}\n`);
const passing = ids.filter((id) => results[id].passes);
console.log(`${ids.length} specimens compared: ${passing.length} match the web (pixels ≥ ${PIXEL_THRESHOLD}, size within ${GEOMETRY_TOLERANCE}pt).`);
for (const id of ids.filter((id) => !results[id].passes)) {
    const { light, dark } = results[id];
    console.log(`  ✗ ${id}: light ${light.score} (${light.dw}, ${light.dh})  dark ${dark.score} (${dark.dw}, ${dark.dh})`);
}
const unbuilt = Object.keys(specimens).filter((id) => !nativeSizes[id]);
console.log(`${unbuilt.length} web specimens have no iPhone equivalent yet.`);

if (update) {
    const kept = Object.fromEntries(Object.entries(recorded).filter(([id]) => !results[id]));
    const scores = { ...kept, ...Object.fromEntries(ids.map((id) => [id, { light: results[id].light, dark: results[id].dark }])) };
    fs.writeFileSync(SCORES, `${JSON.stringify({
        about: 'iPhone gallery scores against the web (client/scripts/component-diff.mjs). A ratchet: they may only improve.',
        specimens: Object.fromEntries(Object.keys(scores).sort().map((id) => [id, scores[id]])),
    }, null, 2)}\n`);

    // Stamp each component whose specimens all pass.
    const catalog = JSON.parse(fs.readFileSync(CATALOG, 'utf8'));
    const commit = execFileSync('git', ['rev-parse', '--short', 'HEAD'], { cwd: root }).toString().trim();
    const byComponent = Object.groupBy(Object.entries(specimens), ([, spec]) => spec.component);
    let stamped = 0;
    for (const [component, entries] of Object.entries(byComponent)) {
        const entry = catalog.components[component];
        if (!entry || !entries.every(([id]) => results[id])) continue;
        const all = entries.map(([id]) => results[id]);
        if (all.every((result) => result.passes)) {
            entry.status = 'matched';
            entry.verified = {
                webHash: entry.webHash, commit, method: 'diff', date: new Date().toISOString().slice(0, 10),
                score: Math.min(...all.flatMap((result) => THEMES.map((theme) => result[theme].score))),
            };
            stamped += 1;
        } else if (entry.status === 'missing') {
            entry.status = 'partial';
        }
    }
    fs.writeFileSync(CATALOG, `${JSON.stringify(catalog, null, 2)}\n`);
    // Rewrites it in the generator's form, with the summary counts current.
    execFileSync('node', ['client/scripts/catalog-components.mjs'], { cwd: root, stdio: 'ignore' });
    console.log(`Recorded ${ids.length} scores; ${stamped} components verified as matching.`);
}

if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}
