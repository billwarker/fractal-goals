#!/usr/bin/env node
// Writes apple/.build/gallery/report.html: every compared specimen with its web | iPhone | difference
// strip in both themes, its score and size difference, then what the iPhone hasn't built yet
// (planning/iphone-component-parity-system-2026-11-30.md §1). Run after component-diff.mjs; the page is
// self-contained (images inline) for publishing as a private review page.
import fs from 'node:fs';
import path from 'node:path';

import { CATALOG, root } from './catalog-components.mjs';

const gallery = path.join(root, 'apple/.build/gallery');
const { threshold, tolerance, results } = JSON.parse(fs.readFileSync(path.join(gallery, 'diff/report.json'), 'utf8'));
const { specimens } = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/component_specs.json'), 'utf8'));
const catalog = JSON.parse(fs.readFileSync(CATALOG, 'utf8')).components;
const escape = (text) => String(text).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
/** A strip as an inline image, shown at its size in points (captured at 3×). */
const image = (theme, id) => {
    const file = path.join(gallery, 'diff', theme, `${id}.png`);
    if (!fs.existsSync(file)) return { src: '', width: 0 };
    const data = fs.readFileSync(file);
    return { src: `data:image/png;base64,${data.toString('base64')}`, width: Math.round(data.readUInt32BE(16) / 3) };
};
const signed = (value) => (value > 0 ? `+${value}` : `${value}`);

const byComponent = new Map();
for (const [id, spec] of Object.entries(specimens)) {
    (byComponent.get(spec.component) ?? byComponent.set(spec.component, []).get(spec.component)).push(id);
}
const compared = [...byComponent].filter(([, ids]) => ids.some((id) => results[id]));
const unbuilt = [...byComponent].filter(([, ids]) => !ids.some((id) => results[id]));
const ids = Object.keys(results);
const passing = ids.filter((id) => results[id].passes).length;
const statuses = Object.values(catalog).reduce((sum, entry) => ({ ...sum, [entry.status]: (sum[entry.status] || 0) + 1 }), {});
const primitives = Object.values(catalog).filter((entry) => entry.layer === 'primitive' && entry.status !== 'web-only');
const primitivesMatched = primitives.filter((entry) => entry.status === 'matched').length;
const date = new Date().toISOString().slice(0, 10);

const specimenRow = (id) => {
    const result = results[id];
    if (!result) return `<li class="specimen missing"><code>${escape(id)}</code><span class="pill pill-muted">Not built on iPhone</span></li>`;
    const themes = ['light', 'dark'].map((theme) => {
        const { score, dw, dh } = result[theme];
        const shot = image(theme, id);
        const size = Math.abs(dw) <= tolerance && Math.abs(dh) <= tolerance;
        return `<figure class="strip">
            <figcaption><span class="theme">${theme}</span>
                <span class="metric ${score >= threshold ? 'ok' : 'bad'}">pixels ${score.toFixed(3)}</span>
                <span class="metric ${size ? 'ok' : 'bad'}">size ${signed(dw)} × ${signed(dh)} pt</span></figcaption>
            <div class="shot"><img src="${shot.src}" style="width: ${shot.width}px" alt="${escape(id)} in ${theme}: web, iPhone, difference" loading="lazy"></div>
        </figure>`;
    }).join('');
    return `<li class="specimen"><div class="specimen-head"><code>${escape(id)}</code>
        <span class="pill ${result.passes ? 'pill-ok' : 'pill-bad'}">${result.passes ? 'Matches' : 'Differs'}</span></div>${themes}</li>`;
};

const componentSection = ([component, specimenIds]) => {
    const entry = catalog[component] || {};
    const native = entry.native ? entry.native.split('#')[1] : 'none yet';
    const verified = entry.verified?.method === 'diff' ? `verified ${entry.verified.date} at ${entry.verified.commit}` : 'not verified';
    return `<section class="component" id="${escape(component.replace(/\W+/g, '-'))}">
        <header class="component-head">
            <h3>${escape(component)}</h3>
            <span class="pill ${entry.status === 'matched' ? 'pill-ok' : 'pill-warn'}">${escape(entry.status || 'unknown')}</span>
            <span class="meta">iPhone: <code>${escape(native)}</code> · used by ${entry.usedBy ?? 0} · ${verified}</span>
        </header>
        <ul class="specimens">${specimenIds.sort().map(specimenRow).join('')}</ul>
    </section>`;
};

const html = `<title>iPhone Component Parity</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=DM+Sans:opsz,wght@9..40,400;9..40,500;9..40,600&family=JetBrains+Mono:wght@400;500&display=swap">
<style>
/* A review sheet in Fractal Goals' own tokens: summary first, then each component's web | iPhone | difference strips. */
:root {
    --bg: #ededec; --surface: #fafaf9; --line: #c4c2bd; --ink: #0a0a0a; --ink-2: #3a3a3a; --muted: #5b5b5b;
    --brand: #0058d6; --ok: #13802b; --bad: #c5060b; --warn: #b85600; --shot: #ffffff;
    --font-body: "DM Sans", -apple-system, "Segoe UI", Helvetica, Arial, sans-serif;
    --font-mono: "JetBrains Mono", Menlo, Consolas, monospace;
}
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {
    --bg: #121419; --surface: #1c242e; --line: #304052; --ink: #e6edf5; --ink-2: #bcc9d8; --muted: #8ea0b7;
    --brand: #4f9cf9; --ok: #3bc57c; --bad: #ef6a6a; --warn: #f59f4d; --shot: #0b0e12; color-scheme: dark } }
:root[data-theme="dark"] {
    --bg: #121419; --surface: #1c242e; --line: #304052; --ink: #e6edf5; --ink-2: #bcc9d8; --muted: #8ea0b7;
    --brand: #4f9cf9; --ok: #3bc57c; --bad: #ef6a6a; --warn: #f59f4d; --shot: #0b0e12; color-scheme: dark }
body { background: var(--bg); color: var(--ink); font: 15px/1.55 var(--font-body);
    padding-left: max(16px, env(safe-area-inset-left, 0px)); padding-right: max(16px, env(safe-area-inset-right, 0px)); padding-block: 32px 64px; }
main { max-width: 1180px; margin: 0 auto; display: grid; gap: 40px; }
h1 { font-size: 30px; font-weight: 600; letter-spacing: -0.02em; margin: 0; text-wrap: balance; }
h2 { font-size: 20px; font-weight: 600; margin: 0; }
h3 { font-size: 16px; font-weight: 600; margin: 0; font-family: var(--font-mono); }
p { margin: 0; max-width: 68ch; color: var(--ink-2); }
code { font-family: var(--font-mono); font-size: 0.86em; }
.intro { display: grid; gap: 12px; }
.eyebrow { font: 500 12px var(--font-mono); letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted); }
.summary { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 12px; }
.stat { background: var(--surface); border: 1px solid var(--line); border-radius: 8px; padding: 14px 16px; display: grid; gap: 2px; }
.stat strong { font-size: 26px; font-weight: 600; font-variant-numeric: tabular-nums; }
.stat span { color: var(--muted); font-size: 13px; }
.rules { font-size: 13px; color: var(--muted); }
.group { display: grid; gap: 20px; }
.component { display: grid; gap: 12px; padding-top: 20px; border-top: 1px solid var(--line); }
.component-head { display: flex; flex-wrap: wrap; align-items: baseline; gap: 8px 12px; }
.meta { color: var(--muted); font-size: 13px; min-width: 0; }
.specimens { list-style: none; margin: 0; padding: 0; display: grid; gap: 16px; }
.specimen { display: grid; gap: 8px; min-width: 0; }
.specimen.missing { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.specimen-head { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
.strip { margin: 0; display: grid; gap: 4px; min-width: 0; }
figcaption { display: flex; flex-wrap: wrap; gap: 6px 14px; font: 12px var(--font-mono); color: var(--muted); }
.theme { text-transform: uppercase; letter-spacing: 0.06em; }
.metric { font-variant-numeric: tabular-nums; }
.metric.ok { color: var(--ok); } .metric.bad { color: var(--bad); font-weight: 500; }
.shot { overflow-x: auto; background: var(--shot); border: 1px solid var(--line); border-radius: 6px; padding: 8px; }
.shot img { display: block; height: auto; max-width: 100%; }
.pill { font: 500 11px var(--font-mono); letter-spacing: 0.04em; text-transform: uppercase; padding: 2px 8px; border-radius: 999px; border: 1px solid currentColor; }
.pill-ok { color: var(--ok); } .pill-bad { color: var(--bad); } .pill-warn { color: var(--warn); } .pill-muted { color: var(--muted); }
.todo { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 8px 24px; margin: 0; padding: 0; list-style: none; }
.todo li { display: flex; justify-content: space-between; gap: 12px; border-bottom: 1px solid var(--line); padding-block: 6px; min-width: 0; }
.todo span { color: var(--muted); font-size: 13px; white-space: nowrap; }
a { color: var(--brand); }
@media (max-width: 520px) { h1 { font-size: 24px; } }
</style>
<main>
    <header class="intro">
        <span class="eyebrow">Fractal Goals · iPhone parity · ${date}</span>
        <h1>iPhone components against mobile web</h1>
        <p>Each shared web component is measured as the web renders it at 390pt, then drawn by its iPhone primitive from those measurements. Every strip shows web, iPhone, then the pixels that differ, in light and dark.</p>
    </header>
    <section class="summary" aria-label="Summary">
        <div class="stat"><strong>${passing} / ${ids.length}</strong><span>specimens match the web</span></div>
        <div class="stat"><strong>${primitivesMatched} / ${primitives.length}</strong><span>shared components verified on iPhone</span></div>
        <div class="stat"><strong>${Object.keys(specimens).length - ids.length}</strong><span>web specimens not built on iPhone yet</span></div>
        <div class="stat"><strong>${statuses.matched || 0} · ${statuses.partial || 0} · ${statuses.missing || 0}</strong><span>catalogue: matched · partial · missing</span></div>
    </section>
    <p class="rules">A specimen matches when at least ${Math.round(threshold * 100)}% of its pixels agree and its size is within ${tolerance}pt of the web's. Scores are a ratchet: a change that lowers one fails CI.</p>
    <section class="group">
        <h2>Compared</h2>
        ${compared.sort(([a], [b]) => a.localeCompare(b)).map(componentSection).join('')}
    </section>
    <section class="group">
        <h2>Not built on iPhone yet</h2>
        <ul class="todo">${unbuilt.sort(([a], [b]) => (catalog[b]?.usedBy ?? 0) - (catalog[a]?.usedBy ?? 0) || a.localeCompare(b))
        .map(([component, list]) => `<li><code>${escape(component)}</code><span>${list.length} specimen${list.length === 1 ? '' : 's'} · used by ${catalog[component]?.usedBy ?? 0}</span></li>`).join('')}</ul>
    </section>
</main>
`;

const target = path.join(gallery, 'report.html');
fs.writeFileSync(target, html);
console.log(`Wrote ${path.relative(root, target)} (${(Buffer.byteLength(html) / 1e6).toFixed(1)} MB).`);
