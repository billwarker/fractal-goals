#!/usr/bin/env node
// Runs tests/fixtures/surface_recipes.json on mobile web (390pt, 3×, touch) against the showcase account on
// scripts/browser_test_server.py (8012): each recipe opens its page, takes its steps and records the surface
// that opens (its box, colours, radius, shadow) with a screenshot of the screen and of the surface, in light
// and dark. apple/App/UITests/SurfaceRecipeTests.swift does the same in the app; surface-diff.mjs compares.
//
//   node scripts/surface-recipes.mjs [--only <id,…>] [--out <dir>] [--pages 4]   (default apple/.build/recipes/web)
import fs from 'node:fs';
import path from 'node:path';

import { chromium } from '@playwright/test';

import { root } from './catalog-components.mjs';
import { resolveDevice } from './lib/parityDevices.mjs';
import { showcaseContext } from './lib/showcaseSession.mjs';

const args = process.argv.slice(2);
const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const out = path.resolve(option('--out', path.join(root, 'apple/.build/recipes/web')));
const onlyArg = option('--only', process.env.RECIPES_ONLY || null);
const only = onlyArg ? onlyArg.split(',').filter(Boolean) : null;
const BASE = process.env.PARITY_BASE_URL || 'http://127.0.0.1:8012';
// The app's safe area on the iPhone the native recipes run on: the space a phone's browser gives the page.
const device = resolveDevice(option('--device', null));
const VIEWPORT = { width: Number(option('--width', device.width)), height: Number(option('--height', device.webHeight)) };
const ROOT_ID = 'sweep-showcase-root';
const { recipes } = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/surface_recipes.json'), 'utf8'));

/** Each kind of surface marks itself in the page (`data-parity-surface`); the topmost when several are open. */
const SURFACES = Object.fromEntries(['modal', 'dropdown', 'sheet', 'card'].map((kind) => [kind, `[data-parity-surface="${kind}"]`]));
const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

async function step(page, { tap }) {
    if (tap.button) return page.getByRole('button', { name: new RegExp(`^${escape(tap.button)}`) }).first().click();
    if (tap.text) return page.getByText(tap.text, { exact: false }).first().click();
    if (tap.day === 'today') {
        const today = await page.evaluate(() => {
            const d = new Date();
            return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
        });
        return page.locator(`.fc-daygrid-day[data-date="${today}"] .fc-daygrid-day-number`).click();
    }
    throw new Error(`Unknown step ${JSON.stringify(tap)}`);
}

function measure(selector) {
    const elements = [...document.querySelectorAll(selector)].filter((element) => element.checkVisibility() && element.getBoundingClientRect().width);
    const element = elements.at(-1);
    if (!element) return null;
    const style = getComputedStyle(element);
    const box = element.getBoundingClientRect();
    // What the surface holds, as assistive technology reads it: its headings, buttons, fields and toggles, each
    // with its accessible name and box within the surface. The app's recipe driver lists the same from its
    // accessibility tree, and surface-diff.mjs matches them by kind and name.
    const kindOf = (node) => {
        const role = node.getAttribute('role');
        const tag = node.tagName.toLowerCase();
        if (/^h[1-6]$/.test(tag) || role === 'heading') return 'heading';
        if (tag === 'input' && ['checkbox', 'radio'].includes(node.type) || ['checkbox', 'radio', 'switch'].includes(role)) return 'toggle';
        // Anything that chooses a value from a list or a system control (the app's are menus and pickers).
        if (tag === 'select' || role === 'combobox' || tag === 'input' && ['date', 'time', 'datetime-local', 'month', 'week', 'color'].includes(node.type)) return 'picker';
        if (['input', 'textarea'].includes(tag) || ['textbox', 'searchbox'].includes(role)) return 'field';
        if (tag === 'button' || role === 'button' || tag === 'a' && node.hasAttribute('href')) return 'button';
        return null;
    };
    const text = (node) => (node?.innerText ?? node?.textContent ?? '').replace(/\s+/g, ' ').trim();
    const nameOf = (node) => {
        const label = node.getAttribute('aria-label');
        if (label) return label.trim();
        const by = node.getAttribute('aria-labelledby');
        if (by) return by.split(/\s+/).map((id) => text(document.getElementById(id))).join(' ').trim();
        if (node.labels?.length) return text(node.labels[0]);
        if (['input', 'textarea', 'select'].includes(node.tagName.toLowerCase())) return node.getAttribute('placeholder') || node.getAttribute('title') || '';
        return text(node);
    };
    // A checkbox or radio inside its label is the label: the whole label is what a tap reaches (and the input may be
    // drawn by it, visually hidden). One labelled from elsewhere is where it is drawn, else where its label is.
    const shown = (node) => {
        const wrapping = node.closest('label');
        if (wrapping && ['checkbox', 'radio'].includes(node.type)) return wrapping;
        return node.checkVisibility() && node.getBoundingClientRect().width > 1 ? node : node.labels?.[0] ?? node;
    };
    const parts = [...element.querySelectorAll('h1,h2,h3,h4,h5,h6,[role],button,a[href],input,textarea,select')]
        .filter((node) => kindOf(node) && shown(node).checkVisibility() && shown(node).getBoundingClientRect().width > 1
            && !node.closest('[aria-hidden="true"]') && !(node.type === 'hidden'))
        .map((node) => {
            const part = shown(node).getBoundingClientRect();
            return { kind: kindOf(node), name: nameOf(node), x: part.x - box.x, y: part.y - box.y, width: part.width, height: part.height };
        });
    return {
        x: box.x, y: box.y, width: box.width, height: box.height,
        radius: parseFloat(style.borderTopLeftRadius), borderWidth: parseFloat(style.borderTopWidth),
        background: style.backgroundColor, border: style.borderTopColor, shadow: style.boxShadow,
        parts,
    };
}

/** Waits until the surface stops moving (an opening animation), rather than for a fixed time. */
async function settled(page, selector) {
    const surface = page.locator(selector).last();
    await surface.waitFor({ timeout: 5000 });
    // Wait for lazy JS chunks (e.g. GoalOptionsView) and API calls (e.g. saved views, heatmaps) to finish.
    await page.waitForLoadState('networkidle', { timeout: 3000 }).catch(() => {});
    // Wait for any inline loading states ("Loading saved views...", "Loading heatmap...", spinners) inside the surface to clear.
    await surface.getByText(/^Loading\b/i).first().waitFor({ state: 'hidden', timeout: 3000 }).catch(() => {});
    await surface.locator('[aria-busy="true"]').first().waitFor({ state: 'detached', timeout: 5000 }).catch(() => {});
    // The opening transitions, once they have started (two frames on), to their end.
    // Content that arrives later starts its own, so look again until none is left: not the ones that never
    // end (a spinner), and never longer than a second in all.
    await page.evaluate(async () => {
        const frame = () => new Promise((done) => requestAnimationFrame(done));
        const deadline = performance.now() + 1000;
        await frame();
        await frame();
        while (performance.now() < deadline && document.getAnimations().some((animation) => animation.playState === 'running'
            && animation.effect?.getComputedTiming().iterations !== Infinity)) await frame();
    });
    // Then the box holding still across three readings.
    let last = null;
    let still = 0;
    for (let tries = 0; tries < 30 && still < 2; tries += 1) {
        const box = await surface.boundingBox();
        const now = box && [box.x, box.y, box.width, box.height].map(Math.round).join(',');
        still = now && now === last ? still + 1 : 0;
        last = now;
        await page.waitForTimeout(50);
    }
}

async function run(page, theme, recipe) {
    const result = results[recipe.id];
    try {
        await page.goto(`${BASE}/${ROOT_ID}/${recipe.open}`);
        await page.waitForLoadState('networkidle');
        // Each tap waits for its target to be visible and still, as Playwright's clicks do.
        for (const each of recipe.steps) await step(page, each);
        await settled(page, SURFACES[recipe.surface]);
        result[theme] = await page.evaluate(measure, SURFACES[recipe.surface]);
        fs.mkdirSync(path.join(out, theme), { recursive: true });
        await page.screenshot({ path: path.join(out, theme, `${recipe.id}.screen.png`) });
        await page.locator(SURFACES[recipe.surface]).last().screenshot({ path: path.join(out, theme, `${recipe.id}.png`) });
    } catch (error) {
        result[theme] = { error: error.message.split('\n')[0] };
    }
}

fs.mkdirSync(out, { recursive: true });
const browser = await chromium.launch();
// A run of some recipes (--only) updates theirs and keeps the rest.
const resultsFile = path.join(out, 'results.json');
const results = fs.existsSync(resultsFile) ? JSON.parse(fs.readFileSync(resultsFile, 'utf8')) : {};
// Both themes at once, each with a few pages working through the recipes (--pages, default 4).
const PAGES = Number(option('--pages', 4));
const queue = recipes.filter((recipe) => !only || only.includes(recipe.id));
// One entry per recipe before the themes start, so the two runs write into the same object.
for (const recipe of queue) results[recipe.id] = { ...results[recipe.id], component: recipe.component, surface: recipe.surface };
try {
    await Promise.all(['light', 'dark'].map(async (theme) => {
        // Signed in as the showcase account from the saved state (lib/showcaseSession.mjs): no sign-in per run.
        const { context, page: first } = await showcaseContext(browser, BASE, { viewport: VIEWPORT, deviceScaleFactor: 3, isMobile: true, hasTouch: true, colorScheme: theme, reducedMotion: 'reduce' });
        // The account's appearance setting would override the theme; pin it, as the sweep does.
        await context.route('**/api/auth/me', async (route) => {
            const response = await route.fetch();
            const body = await response.json().catch(() => null);
            if (body?.preferences) delete body.preferences.appearance;
            await route.fulfill({ response, json: body ?? undefined });
        });
        await context.route('**/api/auth/preferences', (route) => route.fulfill({ status: 204, body: '' }));
        await context.addInitScript((mode) => {
            localStorage.setItem('theme', mode);
            localStorage.setItem('theme-preference', JSON.stringify({ mode }));
        }, theme);
        const pending = [...queue];
        const pages = [first, ...await Promise.all(Array.from({ length: Math.min(PAGES, pending.length) - 1 }, () => context.newPage()))];
        await Promise.all(pages.map(async (page) => {
            for (let recipe = pending.shift(); recipe; recipe = pending.shift()) await run(page, theme, recipe);
        }));
        await context.close();
    }));
} finally {
    await browser.close();
}
fs.writeFileSync(resultsFile, `${JSON.stringify(results, null, 2)}\n`);
for (const [id, result] of Object.entries(results).filter(([id]) => !only || only.includes(id))) {
    const light = result.light;
    console.log(light?.error ? `✗ ${id}: ${light.error}` : `✓ ${id}: ${Math.round(light.width)}×${Math.round(light.height)} at ${Math.round(light.x)},${Math.round(light.y)}`);
}
