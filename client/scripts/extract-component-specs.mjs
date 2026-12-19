#!/usr/bin/env node
// Measures every component gallery specimen (src/gallery/specimens.jsx) as the web renders it on a phone
// (390pt, 3×, touch), in both themes, and writes tests/fixtures/component_specs.json: the contract the
// iPhone primitives are built from (planning/iphone-component-parity-system-2026-11-30.md §2).
// Then run `node ../apple/scripts/generate-component-specs.mjs` for ComponentSpecs.swift.
//
//   node scripts/extract-component-specs.mjs            # write the fixture
//   node scripts/extract-component-specs.mjs --check    # fail if the fixture is stale
//   node scripts/extract-component-specs.mjs --shots <dir>   # also save each specimen's screenshot
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { chromium } from '@playwright/test';
import { createServer } from 'vite';

import { buildCatalog, specSourceHash } from './catalog-components.mjs';

const clientRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const target = path.join(clientRoot, '..', 'tests/fixtures/component_specs.json');
const tokens = JSON.parse(fs.readFileSync(path.join(clientRoot, '..', 'apple/FractalKit/Sources/FractalDesign/Tokens.json'), 'utf8'));
const args = process.argv.slice(2);
const shots = args.includes('--shots') ? path.resolve(args[args.indexOf('--shots') + 1]) : null;
const THEMES = ['light', 'dark'];
const PHONE = { viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true };

/** Runs in the page: the metrics an iPhone view needs, per element. Colours as #rrggbbaa. */
function measure() {
    const canvas = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
    const hex = (value) => {
        if (!value || value === 'transparent') return '#00000000';
        const channels = /rgba?\(([^)]+)\)/.exec(value)?.[1].split(/[\s,/]+/).filter(Boolean).map(Number)
            ?? /color\(srgb ([^)]+)\)/.exec(value)?.[1].split(/[\s/]+/).filter(Boolean).map((part, index) => (index < 3 ? Number(part) * 255 : Number(part)));
        let [r, g, b, a = 1] = channels ?? [];
        if (channels === undefined || channels.some(Number.isNaN)) {
            canvas.clearRect(0, 0, 1, 1);
            canvas.fillStyle = value;
            canvas.fillRect(0, 0, 1, 1);
            [r, g, b, a] = canvas.getImageData(0, 0, 1, 1).data;
            a /= 255;
        }
        return `#${[r, g, b, Math.round(a * 255)].map((n) => Math.round(n).toString(16).padStart(2, '0')).join('')}`;
    };
    // The custom properties each colour is declared with, from the rules that match: they name the token
    // when several share a value. Colour inherits, so the foreground looks up the ancestors too.
    const rules = [];
    const collect = (list) => {
        for (const rule of list) {
            if (rule.media && !matchMedia(rule.media.mediaText).matches) continue;
            if (rule.cssRules && !rule.selectorText) collect(rule.cssRules);
            else if (rule.selectorText) rules.push(rule);
        }
    };
    for (const sheet of document.styleSheets) {
        try { collect(sheet.cssRules); } catch { /* cross-origin (web fonts) */ }
    }
    const PROPERTIES = {
        background: ['background-color', 'background'],
        foreground: ['color'],
        border: ['border-color', 'border-top-color', 'border', 'border-top'],
    };
    const declared = (element, kind) => {
        const names = [];
        for (let node = element; node && names.length === 0; node = kind === 'foreground' ? node.parentElement : null) {
            for (const rule of rules) {
                if (!node.matches(rule.selectorText)) continue;
                for (const property of PROPERTIES[kind]) {
                    for (const [, name] of rule.style.getPropertyValue(property).matchAll(/var\(--([\w-]+)/g)) names.push(name);
                }
            }
        }
        return [...new Set(names.reverse())];
    };
    const px = (value) => (value === 'normal' || value === 'none' || value === 'auto' ? null : Math.round(parseFloat(value) * 100) / 100);
    // The first outer box-shadow, as Chrome writes it: "rgba(…) 0px 1px 2px 0px".
    const shadowOf = (value) => {
        if (!value || value === 'none') return null;
        const first = value.split(/,(?![^(]*\))/)[0].trim();
        if (first.includes('inset')) return null;
        const color = /^(rgba?\([^)]*\)|color\([^)]*\)|#\w+)/.exec(first)?.[1];
        const [x = 0, y = 0, blur = 0, spread = 0] = first.replace(color ?? '', '').trim().split(/\s+/).map((part) => parseFloat(part));
        return { color: hex(color), x, y, blur, spread };
    };
    // The weight that renders: CSS font matching over the faces that loaded (the app loads DM Sans at 400,
    // 500 and 600, so a declared 700 draws at 600).
    const loaded = (family) => [...document.fonts].filter((face) => face.status === 'loaded' && face.family.replace(/["']/g, '') === family && face.style === 'normal')
        .map((face) => Number(face.weight)).filter(Number.isFinite).sort((a, b) => a - b);
    const rendered = (family, wanted) => {
        const weights = loaded(family);
        if (!weights.length || weights.includes(wanted)) return wanted;
        const above = weights.filter((w) => w > wanted);
        const below = weights.filter((w) => w < wanted).reverse();
        if (wanted > 500) return above[0] ?? below[0];
        if (wanted < 400) return below[0] ?? above[0];
        return weights.find((w) => w > wanted && w <= 500) ?? below[0] ?? above[0];
    };
    const metrics = (element, origin) => {
        const style = getComputedStyle(element);
        const box = element.getBoundingClientRect();
        const family = style.fontFamily.split(',')[0].replace(/["']/g, '').trim();
        const declaredWeight = Number(style.fontWeight);
        const weight = rendered(family, declaredWeight);
        return {
            ...(origin ? { x: Math.round((box.x - origin.x) * 100) / 100, y: Math.round((box.y - origin.y) * 100) / 100 } : {}),
            width: Math.round(box.width * 100) / 100,
            height: Math.round(box.height * 100) / 100,
            fontFamily: family,
            fontSize: px(style.fontSize),
            fontWeight: weight,
            ...(weight !== declaredWeight ? { fontWeightDeclared: declaredWeight } : {}),
            lineHeight: px(style.lineHeight),
            letterSpacing: px(style.letterSpacing),
            padding: ['Top', 'Right', 'Bottom', 'Left'].map((side) => px(style[`padding${side}`])),
            borderWidth: px(style.borderTopWidth),
            borderStyle: style.borderTopStyle,
            radius: px(style.borderTopLeftRadius),
            minHeight: px(style.minHeight),
            gap: px(style.columnGap),
            opacity: Number(style.opacity),
            background: hex(style.backgroundColor),
            foreground: hex(style.color),
            border: hex(style.borderTopColor),
            shadow: shadowOf(style.boxShadow),
            declared: Object.fromEntries(Object.keys(PROPERTIES).map((kind) => [kind, declared(element, kind)])),
        };
    };
    return [...document.querySelectorAll('[data-gallery-id]')].map((holder) => {
        const error = holder.querySelector('[data-gallery-error]');
        const root = holder.dataset.galleryTarget ? document.querySelector(holder.dataset.galleryTarget) : holder.firstElementChild;
        if (error || !root) return { id: holder.dataset.galleryId, error: error?.dataset.galleryError || 'Rendered nothing' };
        if (!root.checkVisibility() || !root.getBoundingClientRect().width) return { id: holder.dataset.galleryId, error: 'Rendered nothing visible' };
        const parts = {};
        for (const [name, selector] of Object.entries(JSON.parse(holder.dataset.galleryParts || '{}'))) {
            const element = root.matches(selector) && !selector.startsWith(':scope') ? root : root.querySelector(selector);
            // A part the phone layout hides (a page header's subtitle) isn't part of the spec.
            if (element && element.checkVisibility() && element.getBoundingClientRect().width) parts[name] = metrics(element, root.getBoundingClientRect());
        }
        return { id: holder.dataset.galleryId, component: holder.dataset.galleryComponent, root: metrics(root), parts };
    });
}

/**
 * The token whose value this colour has in both themes, when there is one: the one the CSS declares
 * (latest rule first), else the shortest name with that value.
 */
function tokenFor(light, dark, declared) {
    if (light === '#00000000' && dark === '#00000000') return 'clear';
    const matches = (name) => tokens.colors.light[name] === light && tokens.colors.dark[name] === dark;
    return declared.find(matches)
        ?? Object.keys(tokens.colors.light).filter(matches).sort((a, b) => a.length - b.length || a.localeCompare(b))[0]
        ?? null;
}

const COLORS = ['background', 'foreground', 'border'];
function merge(byTheme) {
    const [light, dark] = THEMES.map((theme) => byTheme[theme]);
    const spec = {};
    for (const key of Object.keys(dark)) {
        if (key === 'declared') continue;
        if (key === 'shadow') {
            spec.shadow = dark.shadow && light.shadow
                ? { ...dark.shadow, color: { token: tokenFor(light.shadow.color, dark.shadow.color, []), light: light.shadow.color, dark: dark.shadow.color } }
                : null;
            continue;
        }
        if (key === 'border' && !dark.borderWidth && !light.borderWidth) {
            spec[key] = null;
        } else if (COLORS.includes(key)) {
            spec[key] = { token: tokenFor(light[key], dark[key], dark.declared[key]), light: light[key], dark: dark[key] };
        } else {
            spec[key] = dark[key];
            if (JSON.stringify(light[key]) !== JSON.stringify(dark[key])) spec[`${key}Light`] = light[key];
        }
    }
    return spec;
}

const server = await createServer({ root: clientRoot, logLevel: 'error', server: { port: 0, host: '127.0.0.1' } });
await server.listen();
const base = server.resolvedUrls.local[0];
const browser = await chromium.launch();
const measured = {};
const failures = [];
try {
    for (const theme of THEMES) {
        const context = await browser.newContext({ ...PHONE, colorScheme: theme });
        const page = await context.newPage();
        page.on('pageerror', (error) => failures.push(`${theme}: ${error.message}`));
        // A fixed, paused clock: time-driven states (LoadingState's "still loading" escalation) hold
        // still, so the specs and screenshots don't depend on how long the run takes.
        const start = new Date('2026-01-05T10:00:00Z');
        // Installed a minute early: pauseAt only moves forward, and the clock has run on since install.
        await page.clock.install({ time: new Date(start.getTime() - 60_000) });
        await page.clock.pauseAt(start);
        await page.goto(`${base}gallery.html?theme=${theme}`, { waitUntil: 'networkidle' });
        await page.clock.runFor(1000);
        await page.waitForSelector('[data-gallery-id]');
        // Measure at rest: a spinning spinner's box changes from one frame to the next.
        await page.addStyleTag({ content: '*, *::before, *::after { animation: none !important; transition: none !important; }' });
        await page.evaluate(() => document.fonts.ready);
        // An opening modal focuses its first control; measure at rest, without focus rings.
        await page.evaluate(() => document.activeElement?.blur());
        for (const item of await page.evaluate(measure)) {
            if (item.error) failures.push(`${item.id}: ${item.error}`);
            else (measured[item.id] ??= {})[theme] = item;
        }
        if (shots) {
            fs.mkdirSync(path.join(shots, theme), { recursive: true });
            // One specimen showing at a time: the whole gallery at 3× is taller than Chromium captures.
            for (const id of Object.keys(measured)) {
                const target = await page.evaluate((only) => {
                    for (const holder of document.querySelectorAll('[data-gallery-id]')) holder.parentElement.hidden = holder.dataset.galleryId !== only;
                    // Overlays portal to the page: show only the one this specimen targets.
                    const targetSelector = document.querySelector(`[data-gallery-id="${only}"]`).dataset.galleryTarget;
                    const targeted = targetSelector ? document.querySelector(targetSelector) : null;
                    for (const layer of document.body.children) {
                        if (layer.id === 'root' || layer.tagName === 'SCRIPT') continue;
                        layer.style.visibility = targeted && layer.contains(targeted) ? '' : 'hidden';
                    }
                    window.scrollTo(0, 0);
                    // An inline control sits on a text baseline, at a fraction of a pixel: aligned to the top
                    // of its line it starts on a whole one, like the iPhone's, with its own layout unchanged.
                    const holder = document.querySelector(`[data-gallery-id="${only}"]`);
                    if (holder.firstElementChild && getComputedStyle(holder.firstElementChild).display.startsWith('inline')) {
                        holder.firstElementChild.style.verticalAlign = 'top';
                    }
                    return holder.dataset.galleryTarget ?? null;
                }, id);
                const element = page.locator(target ?? `[data-gallery-id="${id}"] > :first-child`);
                await element.screenshot({ path: path.join(shots, theme, `${id}.png`), animations: 'disabled' });
            }
        }
        await context.close();
    }
} finally {
    await browser.close();
    await server.close();
}

const specimens = {};
for (const id of Object.keys(measured).sort()) {
    const { light, dark } = measured[id];
    const parts = {};
    for (const name of Object.keys(dark.parts).sort()) parts[name] = merge({ light: light.parts[name], dark: dark.parts[name] });
    const spec = { component: dark.component, root: merge({ light: light.root, dark: dark.root }), ...(Object.keys(parts).length ? { parts } : {}) };
    spec.specHash = createHash('sha1').update(JSON.stringify(spec)).digest('hex').slice(0, 12);
    specimens[id] = spec;
}
// What each component's specs were measured from: check-components flags them stale when it changes.
const { components } = buildCatalog();
const sources = Object.fromEntries([...new Set(Object.values(specimens).map(({ component }) => component))].sort()
    .map((id) => [id, specSourceHash(id, components)]));
const text = `${JSON.stringify({
    source: 'client/src/gallery/specimens.jsx, measured by client/scripts/extract-component-specs.mjs',
    device: { width: PHONE.viewport.width, scale: PHONE.deviceScaleFactor, pointer: 'coarse' },
    sources,
    specimens,
}, null, 2)}\n`;

if (failures.length) {
    console.error(failures.map((failure) => `✗ ${failure}`).join('\n'));
    process.exit(1);
}
if (args.includes('--check')) {
    const current = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '';
    if (current !== text) {
        console.error('tests/fixtures/component_specs.json is stale: run node scripts/extract-component-specs.mjs');
        process.exit(1);
    }
    console.log(`Component specs are current (${Object.keys(specimens).length} specimens).`);
} else {
    fs.writeFileSync(target, text);
    console.log(`Wrote tests/fixtures/component_specs.json: ${Object.keys(specimens).length} specimens in light and dark.`);
}
