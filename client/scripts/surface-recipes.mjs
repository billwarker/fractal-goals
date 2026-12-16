#!/usr/bin/env node
// Runs tests/fixtures/surface_recipes.json on mobile web (390pt, 3×, touch) against the showcase account on
// scripts/browser_test_server.py (8012): each recipe opens its page, takes its steps and records the surface
// that opens (its box, colours, radius, shadow) with a screenshot of the screen and of the surface, in light
// and dark. apple/App/UITests/SurfaceRecipeTests.swift does the same in the app; surface-diff.mjs compares.
//
// Steps (the file's `vocabulary`): tap, press (held), type, clear, focus, blur, toggle, select, scroll, hold,
// fail and release (the network, as `network` sets it before the page opens), and checkpoint, which records what's open at that moment as `<id>#<name>` before the steps go on. A recipe or
// checkpoint measures an overlay (`surface`) or a part of the page marked `data-parity-region` (`surface:
// "region"`, `region: <name>`).
//
//   node scripts/surface-recipes.mjs [--only <id,…>] [--out <dir>] [--pages 4]   (default apple/.build/recipes/web)
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

import { chromium, request } from '@playwright/test';

import { SHOWCASE_ROOT_ID } from '../e2e/demoIds.js';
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
const ROOT_ID = SHOWCASE_ROOT_ID;
const { recipes } = JSON.parse(fs.readFileSync(path.join(root, 'tests/fixtures/surface_recipes.json'), 'utf8'));

/** Each kind of surface marks itself in the page (`data-parity-surface`); the topmost when several are open. */
const SURFACES = Object.fromEntries(['modal', 'dropdown', 'sheet', 'card'].map((kind) => [kind, `[data-parity-surface="${kind}"]`]));
const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const startsWith = (text) => new RegExp(`^\\s*${escape(text)}`, 'i');

/** What a recipe or checkpoint measures: its result key part, and where it is in the page. */
export function target({ surface, region }) {
    if (surface === 'region') return { kind: `region.${region}`, selector: `[data-parity-region="${region}"]` };
    // The whole screen: the viewport, as the app's safe area.
    if (surface === 'page') return { kind: 'page', selector: 'body' };
    return { kind: surface, selector: SURFACES[surface] };
}

/** A text field (or search, number, or text area) by its accessible name or placeholder. */
const field = (page, name) => page.getByRole('textbox', { name: startsWith(name) })
    .or(page.getByRole('searchbox', { name: startsWith(name) }))
    .or(page.getByRole('spinbutton', { name: startsWith(name) }))
    .or(page.getByPlaceholder(startsWith(name)))
    .first();

/** What a tap or press reaches: a button by its name, an element by its text, or today in the calendar. */
async function reach(page, { button, text, day }) {
    // A <details>' summary is a button too, though Playwright's roles leave it out (its text can start with an
    // animated icon's <style>, so it's matched anywhere in it).
    if (button) {
        return page.getByRole('button', { name: new RegExp(`^${escape(button)}`) })
            .or(page.locator('summary').filter({ hasText: button }))
            .filter({ visible: true }).first();
    }
    if (text) return page.getByText(text, { exact: false }).first();
    if (day === 'today') {
        const today = await page.evaluate(() => {
            const d = new Date();
            return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
        });
        return page.locator(`.fc-daygrid-day[data-date="${today}"] .fc-daygrid-day-frame`);
    }
    throw new Error(`Nothing named in ${JSON.stringify({ button, text, day })}`);
}

/**
 * The recipe's network, as the app's UI-test transport has it (UITestRequests): a request to the API whose path
 * contains a held fragment waits until released, one containing a failed fragment answers 500. Everything
 * else goes on to the context's own routes.
 */
function network(page) {
    const rules = { hold: [], fail: [], released: null, release: () => {} };
    const reset = () => {
        rules.release();
        rules.hold = [];
        rules.fail = [];
        rules.released = new Promise((resolve) => { rules.release = resolve; });
    };
    reset();
    const handler = async (route) => {
        const { pathname } = new URL(route.request().url());
        if (rules.fail.some((fragment) => pathname.includes(fragment))) {
            return route.fulfill({ status: 500, json: { error: 'Test failure' } });
        }
        if (rules.hold.some((fragment) => pathname.includes(fragment))) await rules.released;
        return route.fallback();
    };
    return { rules, reset, handler, held: () => rules.hold.length > 0 };
}

async function step(page, each, net) {
    if (each.tap) return (await reach(page, each.tap)).click();
    if (each.hold) return net.rules.hold.push(each.hold);
    if (each.fail) return net.rules.fail.push(each.fail);
    if (each.release) return net.reset();
    // Held, as a finger's long press.
    if (each.press) return (await reach(page, each.press)).click({ delay: 700 });
    // Key by key, as typing is, so what reacts to each keystroke (hints, search) does.
    if (each.type) {
        const box = field(page, each.type.field);
        await box.click();
        return box.pressSequentially(each.type.text);
    }
    if (each.clear) return field(page, each.clear.field).fill('');
    if (each.focus) return field(page, each.focus.field).focus();
    if (each.blur) return page.evaluate(() => document.activeElement?.blur());
    if (each.toggle) {
        const name = startsWith(each.toggle.name);
        const control = page.getByRole('switch', { name }).or(page.getByRole('checkbox', { name })).or(page.getByRole('radio', { name })).first();
        await control.scrollIntoViewIfNeeded().catch(() => {});
        // A visually hidden radio or scrolled checkbox (as GoalModal's levels or AuthModal's consent are).
        return control.click({ timeout: 3000 }).catch(() => control.evaluate((node) => node.click()));
    }
    if (each.select) {
        const picker = page.getByRole('combobox', { name: startsWith(each.select.picker) })
            .or(page.getByRole('button', { name: startsWith(each.select.picker) })).first();
        if (await picker.evaluate((node) => node.tagName === 'SELECT')) return picker.selectOption({ label: each.select.option });
        await picker.click();
        const name = startsWith(each.select.option);
        return page.getByRole('option', { name }).or(page.getByRole('menuitem', { name })).or(page.getByRole('menuitemradio', { name }))
            .or(page.getByRole('button', { name })).last().click();
    }
    if (each.scroll) return page.getByText(each.scroll.to, { exact: false }).first().scrollIntoViewIfNeeded();
    throw new Error(`Unknown step ${JSON.stringify(each)}`);
}

function measure(selector) {
    const elements = [...document.querySelectorAll(selector)].filter((element) => element.checkVisibility() && element.getBoundingClientRect().width);
    const element = elements.at(-1);
    if (!element) return null;
    const style = getComputedStyle(element);
    // The page is what's on screen: the viewport, and the parts inside it.
    const page = selector === 'body';
    const box = page ? new DOMRect(0, 0, window.innerWidth, window.innerHeight) : element.getBoundingClientRect();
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
        // A <details>' summary is its button, as assistive technology reads it.
        // A listbox's option is chosen as a button is (GoalModal's shape tray).
        if (tag === 'button' || ['button', 'option'].includes(role) || tag === 'summary' || tag === 'a' && node.hasAttribute('href')) return 'button';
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
        if (wrapping && ['checkbox', 'radio'].includes(node.type)) {
            if (wrapping.getBoundingClientRect().width > 1) return wrapping;
            // A label that's `display: contents` draws no box: what it shows (GoalModal's level name) is the control.
            const drawn = [...wrapping.children].find((child) => child !== node && child.getBoundingClientRect().width > 1);
            if (drawn) return drawn;
        }
        return node.checkVisibility() && node.getBoundingClientRect().width > 1 ? node : node.labels?.[0] ?? node;
    };
    const parts = [...element.querySelectorAll('h1,h2,h3,h4,h5,h6,[role],button,summary,a[href],input,textarea,select')]
        .filter((node) => kindOf(node) && shown(node).checkVisibility() && shown(node).getBoundingClientRect().width > 1
            && !node.closest('[aria-hidden="true"]') && !(node.type === 'hidden'))
        .filter((node) => {
            if (!page) return true;
            const part = shown(node).getBoundingClientRect();
            const [x, y] = [part.x + part.width / 2, part.y + part.height / 2];
            return x >= 0 && y >= 0 && x <= box.width && y <= box.height;
        })
        .map((node) => {
            const part = shown(node).getBoundingClientRect();
            return { kind: kindOf(node), name: nameOf(node), x: part.x - box.x, y: part.y - box.y, width: part.width, height: part.height };
        });
    // What it announces (an error, a status, a hint read out as it changes): the app must say the same.
    // Its own words: a control inside it (a Retry button) is a part of its own.
    const said = (node) => {
        const copy = node.cloneNode(true);
        copy.querySelectorAll('button, a, input, select, textarea').forEach((control) => control.remove());
        // textContent runs a heading into the line under it ("…yetCreate…"); a block ends a word, as it does on screen.
        copy.querySelectorAll('p, div, li, dt, dd, h1, h2, h3, h4, h5, h6, header, footer, section').forEach((block) => block.append(' '));
        return (copy.textContent ?? '').replace(/\s+/g, ' ').trim();
    };
    const messages = [...element.querySelectorAll('[role="alert"], [role="status"], [aria-live]')]
        .filter((node) => node.checkVisibility() && !node.closest('[aria-hidden="true"]'))
        .map(said).filter(Boolean);
    return {
        messages,
        x: box.x, y: box.y, width: box.width, height: box.height,
        radius: parseFloat(style.borderTopLeftRadius), borderWidth: parseFloat(style.borderTopWidth),
        background: style.backgroundColor, border: style.borderTopColor, shadow: style.boxShadow,
        parts,
    };
}

/**
 * Waits until the surface stops moving (an opening animation), rather than for a fixed time. While requests
 * are held, the loading state is what's wanted: no waiting for it to finish.
 */
async function settled(page, selector, loading = false) {
    const surface = page.locator(selector).last();
    await surface.waitFor({ timeout: 5000 });
    if (loading) return page.waitForTimeout(300);
    // Wait for lazy JS chunks (e.g. GoalOptionsView) and API calls (e.g. saved views, heatmaps) to finish.
    await page.waitForLoadState('networkidle', { timeout: 3000 }).catch(() => {});
    // Wait for any inline loading states ("Loading saved views...", "Loading heatmap...", spinners) inside the surface to clear.
    await surface.getByText(/^Loading\b/i).first().waitFor({ state: 'hidden', timeout: 3000 }).catch(() => {});
    await surface.locator('[aria-busy="true"]').first().waitFor({ state: 'detached', timeout: 5000 }).catch(() => {});
    // The opening transitions, once they have started (two frames on), to their end.
    // Content that arrives later starts its own, so look again until none is left: not the ones that never
    // end (a spinner), and never longer than a second in all.
    // Wait for in-flight requests (such as form submission) to settle before measuring, unless held.
    if (!loading) await page.waitForLoadState('networkidle').catch(() => {});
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

/** What's open now, measured and captured as `key` (the recipe's id, or `<id>#<checkpoint>`). */
async function capture(page, theme, key, { kind, selector }, component, loading) {
    const result = (results[key] ??= {});
    Object.assign(result, { component, surface: kind });
    await settled(page, selector, loading);
    result[theme] = await page.evaluate(measure, selector);
    fs.mkdirSync(path.join(out, theme), { recursive: true });
    await page.screenshot({ path: path.join(out, theme, `${fileName(key)}.screen.png`) });
    if (kind === 'page') fs.copyFileSync(path.join(out, theme, `${fileName(key)}.screen.png`), path.join(out, theme, `${fileName(key)}.png`));
    else await page.locator(selector).last().screenshot({ path: path.join(out, theme, `${fileName(key)}.png`) });
}

let showcaseApi = null;
/** The showcase account's API, signed in with a token as apple/scripts/parity-extras.mjs is. */
async function api() {
    if (!showcaseApi) {
        const signIn = await request.newContext({ baseURL: `${BASE}/api/` });
        const answer = await (await signIn.post('auth/login', { data: { username_or_email: 'sweep_admin', password: 'SweepAdmin123!' } })).json();
        await signIn.dispose();
        showcaseApi = await request.newContext({
            baseURL: `${BASE}/api/`, extraHTTPHeaders: { Authorization: `Bearer ${answer.token || answer.access_token}` },
        });
    }
    return showcaseApi;
}

/** Opens or closes parity-extras.mjs's "Circuit practice", the session it leaves running for the captures
 * (`running: "none"`: Create Session opens a running session instead, so its recipes need none). */
async function setCircuitPractice(open) {
    const client = await api();
    const list = await (await client.get(`${ROOT_ID}/sessions?limit=200`)).json().catch(() => ({}));
    const session = (list.sessions || []).find((each) => each.name === 'Circuit practice');
    if (session) await client.put(`${ROOT_ID}/sessions/${session.id}`, { data: { completed: !open } });
}

/** A result's key as a file name: `#` would end a URL in the report. */
export const fileName = (key) => key.replace('#', '~');

async function run(browser, shared, theme, recipe) {
    let key = recipe.id;
    let signedOutContext = null;
    // A signed-out recipe runs in a fresh context without the saved showcase session.
    // A recipe whose steps can change the theme by the time of day (Settings' Scheduled) runs at an hour that
    // keeps the run's theme, as the app's test appearance holds it: on a page of its own, so the clock goes
    // with it.
    let page = shared;
    if (recipe.session === 'signed-out') {
        signedOutContext = await browser.newContext({
            viewport: VIEWPORT, deviceScaleFactor: 3, isMobile: true, hasTouch: true, colorScheme: theme, reducedMotion: 'reduce',
        });
        await signedOutContext.addInitScript((mode) => {
            localStorage.setItem('theme', mode);
            localStorage.setItem('theme-preference', JSON.stringify({ mode: 'system' }));
        }, theme);
        page = await signedOutContext.newPage();
    } else if (recipe.clock === 'theme') {
        page = await shared.context().newPage();
    }
    if (recipe.clock === 'theme' && page !== shared) {
        const now = new Date();
        now.setHours(theme === 'dark' ? 23 : 12, 0, 0, 0);
        await page.clock.setFixedTime(now);
    }
    const net = network(page);
    net.rules.hold.push(...recipe.network?.hold ?? []);
    net.rules.fail.push(...recipe.network?.fail ?? []);
    await page.route('**/api/**', net.handler);
    try {
        await page.goto(recipe.open.startsWith('/') ? `${BASE}${recipe.open}` : `${BASE}/${ROOT_ID}/${recipe.open}`);
        if (!net.held()) await page.waitForLoadState('networkidle');
        // Signed out on mobile web, `/` is the fractal list with a LOG IN link that opens AuthModal;
        // on iPhone, signing out shows SignInView directly.
        if (recipe.session === 'signed-out' && recipe.surface === 'modal' && recipe.open === '/') {
            const loginLink = page.getByText('LOG IN', { exact: true }).first();
            if (await loginLink.isVisible()) await loginLink.dispatchEvent('click');
        }
        // Each tap waits for its target to be visible and still, as Playwright's clicks do.
        for (const each of recipe.steps) {
            if (each.checkpoint) {
                key = `${recipe.id}#${each.checkpoint}`;
                await capture(page, theme, key, target(each.surface ? each : recipe), recipe.component, net.held());
                // Captured: a later step's failure is the recipe's.
                key = recipe.id;
            } else {
                await step(page, each, net);
            }
        }
        key = recipe.id;
        await capture(page, theme, key, target(recipe), recipe.component, net.held());
    } catch (error) {
        (results[key] ??= { component: recipe.component, surface: target(recipe).kind })[theme] = { error: error.message.split('\n')[0] };
    } finally {
        net.reset();
        await page.unroute('**/api/**', net.handler);
        if (signedOutContext) await signedOutContext.close();
        else if (page !== shared) await page.close();
    }
}

// Run as a script; surface-diff.mjs imports `target` and `fileName` from it.
let results = {};
if (import.meta.url === pathToFileURL(process.argv[1]).href) await main();

async function main() {
    fs.mkdirSync(out, { recursive: true });
    const browser = await chromium.launch();
    // A run of some recipes (--only) updates theirs and keeps the rest.
    const resultsFile = path.join(out, 'results.json');
    results = fs.existsSync(resultsFile) ? JSON.parse(fs.readFileSync(resultsFile, 'utf8')) : {};
    // Both themes at once, each with a few pages working through the recipes (--pages, default 4).
    const PAGES = Number(option('--pages', 4));
    const queue = recipes.filter((recipe) => !only || only.includes(recipe.id));
    // One entry per recipe before the themes start, so the two runs write into the same object.
    for (const recipe of queue) results[recipe.id] = { ...results[recipe.id], component: recipe.component, surface: target(recipe).kind };
    // Recipes with running: "none" close "Circuit practice" on the server; run them in their own pass after
    // the normal batch so parallel pages don't re-open it mid-recipe (causing Create Session to redirect).
    const normal = queue.filter((recipe) => recipe.running !== 'none');
    const withoutRunning = queue.filter((recipe) => recipe.running === 'none');
    async function runBatch(batch, pageCount = PAGES) {
        if (!batch.length) return;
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
            // The preference is System, as the app's account has it; the emulated colour scheme picks light or dark.
            await context.addInitScript((mode) => {
                localStorage.setItem('theme', mode);
                localStorage.setItem('theme-preference', JSON.stringify({ mode: 'system' }));
            }, theme);
            const pending = [...batch];
            const pages = [first, ...await Promise.all(Array.from({ length: Math.min(pageCount, pending.length) - 1 }, () => context.newPage()))];
            await Promise.all(pages.map(async (page) => {
                for (let recipe = pending.shift(); recipe; recipe = pending.shift()) await run(browser, page, theme, recipe);
            }));
            await context.close();
        }));
    }
    try {
        await runBatch(normal);
        if (withoutRunning.length) {
            await setCircuitPractice(false);
            try {
                await runBatch(withoutRunning);
            } finally {
                await setCircuitPractice(true);
            }
        }
        // A slow server (a shared CI machine) can time a recipe out while the others crowd it: each that
        // failed runs once more on its own, so only what fails alone is reported.
        const failed = (recipe) => Object.entries(results)
            .some(([id, result]) => id.split('#')[0] === recipe.id && (result.light?.error || result.dark?.error));
        const again = normal.filter(failed);
        if (again.length) await runBatch(again, 1);
        const againWithout = withoutRunning.filter(failed);
        if (againWithout.length) {
            await setCircuitPractice(false);
            try {
                await runBatch(againWithout, 1);
            } finally {
                await setCircuitPractice(true);
            }
        }
    } finally {
        await browser.close();
    }
    fs.writeFileSync(resultsFile, `${JSON.stringify(results, null, 2)}\n`);
    for (const [id, result] of Object.entries(results).filter(([id]) => !only || only.includes(id.split('#')[0]))) {
        const light = result.light;
        if (!light) continue;
        console.log(light.error ? `✗ ${id}: ${light.error}` : `✓ ${id}: ${Math.round(light.width)}×${Math.round(light.height)} at ${Math.round(light.x)},${Math.round(light.y)}`);
    }
}
