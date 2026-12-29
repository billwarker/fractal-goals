import { expect, test } from '@playwright/test';

import { openGoalFromTree } from './support/goals.js';
import { apiToken, openOrigin } from './support/session.js';

// Creating a goal saves everything or nothing, once; deleting can be undone. Each test makes its own parent
// under the "Browser Planning" fractal, and runs on a desktop and a phone; the layout test adds 320 px.
let headers;
let root;
let parent;
let nth = 0;

test.beforeEach(async ({ page }, testInfo) => {
    await page.addInitScript(() => localStorage.setItem('fractal_timezone_preference', 'UTC'));
    await openOrigin(page);
    headers = { Authorization: `Bearer ${apiToken()}` };
    root = `browser-plan-root-${testInfo.project.name}`;
    nth += 1;
    parent = await seed(page, { name: `Parent ${testInfo.workerIndex}-${nth}-${Date.now() % 100000}`, type: 'LongTermGoal', parent_id: root });
});

test.afterEach(async ({ page, context }) => {
    await context.setOffline(false);
    await page.request.delete(`/api/${root}/goals/${parent.id}`, { headers });
});

async function seed(page, data) {
    const response = await page.request.post(`/api/${root}/goals`, { headers, data });
    expect(response.ok(), await response.text()).toBeTruthy();
    return response.json();
}

async function childrenOf(page) {
    const goal = await (await page.request.get(`/api/${root}/goals/${parent.id}`, { headers })).json();
    return goal.children || [];
}

/** The parent's details, open from its own link. */
async function openParent(page) {
    await page.goto(`/${root}/goals?goalId=${parent.id}`);
    const dialog = page.getByRole('dialog', { name: parent.name });
    const pane = page.getByRole('button', { name: '+ Add Child Goal', exact: true });
    await openGoalFromTree(page, parent.name, pane.or(dialog.getByRole('button', { name: 'Options', exact: true })).first());
}

async function startChild(page) {
    await page.getByRole('button', { name: '+ Add Child Goal', exact: true }).first().click();
    // A dialog on phones; the tree's side pane on desktop.
    const dialog = page.getByRole('dialog', { name: 'New goal' });
    await expect(steps(page)).toBeVisible();
    const form = await dialog.count() ? dialog : page;
    await expect(form.getByRole('textbox', { name: 'Name', exact: true })).toBeVisible();
    return form;
}

/** The create form's steps, on screen for as long as the form is. */
const steps = (page) => page.getByRole('navigation', { name: 'Goal creation steps' });
const openStep = (page, name) => steps(page).getByRole('button', { name: new RegExp(name) }).click();

/** On a phone the footer steps aside while a field has the keyboard. */
const leaveField = (page) => page.evaluate(() => document.activeElement?.blur());
const createButton = (form) => form.getByRole('button', { name: 'Create', exact: true });

test('saves a goal with its sequence once, then deletes it and brings it back', async ({ page }) => {
    test.setTimeout(60_000);
    const first = await seed(page, { name: 'First step', type: 'MidTermGoal', parent_id: parent.id });
    const creates = [];
    page.on('request', (request) => {
        if (request.method() === 'POST' && /\/goals$/.test(new URL(request.url()).pathname)) creates.push(request.postDataJSON());
    });
    await openParent(page);
    const form = await startChild(page);
    await form.getByRole('textbox', { name: 'Name', exact: true }).fill('Second step');
    await leaveField(page);
    await openStep(page, 'Sequence');
    await form.getByRole('button', { name: 'Add First step' }).click();
    // The new goal goes last, so the goal under way stays the active one.
    await expect(form.getByRole('list', { name: 'Sequence order' }).getByRole('listitem').last()).toContainText('Second step');
    await createButton(form).dblclick();
    await expect(steps(page)).toHaveCount(0);

    expect(creates).toHaveLength(1);
    expect(creates[0].sequence.goal_ids).toEqual([first.id, creates[0].id]);
    const saved = await childrenOf(page);
    expect(saved.map((goal) => goal.name).sort()).toEqual(['First step', 'Second step']);
    // Finish came back to the parent.
    await expect(page.getByRole('button', { name: '+ Add Child Goal', exact: true }).first()).toBeVisible();

    const second = saved.find((goal) => goal.name === 'Second step');
    await page.goto(`/${root}/goals`);
    await openGoalFromTree(page, 'Second step', page.getByRole('button', { name: 'Options', exact: true }).first());
    await page.getByRole('button', { name: 'Options', exact: true }).first().click();
    await page.getByRole('button', { name: /^Delete Goal/ }).first().click();
    await expect(page.getByText('You can undo this right after.')).toBeVisible();
    const remove = page.getByRole('button', { name: 'Delete Goal', exact: true }).last();
    await expect(remove).toBeDisabled();
    await page.getByRole('textbox', { name: 'Type delete to confirm' }).fill('delete');
    await leaveField(page);
    await remove.click();
    const undo = page.getByRole('button', { name: 'Undo' });
    await expect(undo).toBeVisible();
    await expect.poll(async () => (await childrenOf(page)).map((goal) => goal.id)).toEqual([first.id]);
    await undo.click();
    await expect.poll(async () => (await childrenOf(page)).map((goal) => goal.id).sort()).toEqual([first.id, second.id].sort());
});

test('a refused goal opens the step with the problem, keeps the draft and saves on the next try', async ({ page }) => {
    await openParent(page);
    const form = await startChild(page);
    await leaveField(page);
    await createButton(form).click();
    await expect(form.getByText('Goal Name is required')).toBeVisible();
    await expect(form.getByRole('textbox', { name: 'Name', exact: true })).toBeFocused();

    await page.route(`**/api/${root}/goals`, (route) => (route.request().method() === 'POST'
        ? route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ error: 'That name is taken', field: 'name', code: 'invalid' }) })
        : route.continue()));
    await form.getByRole('textbox', { name: 'Name', exact: true }).fill('Tried twice');
    await leaveField(page);
    await openStep(page, 'Completion');
    await createButton(form).click();
    await expect(form.getByText('That name is taken', { exact: true })).toBeVisible();
    await expect(form.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue('Tried twice');
    await expect(form.getByRole('textbox', { name: 'Name', exact: true })).toBeFocused();
    expect(await childrenOf(page)).toHaveLength(0);

    await page.unroute(`**/api/${root}/goals`);
    await leaveField(page);
    await createButton(form).click();
    await expect(steps(page)).toHaveCount(0);
    expect((await childrenOf(page)).map((goal) => goal.name)).toEqual(['Tried twice']);
});

test('a goal saved but not answered is not made twice', async ({ page }) => {
    await openParent(page);
    const form = await startChild(page);
    await form.getByRole('textbox', { name: 'Name', exact: true }).fill('Lost answer');
    await leaveField(page);
    // The server saves it; the answer never arrives.
    let lost = false;
    await page.route(`**/api/${root}/goals`, async (route) => {
        if (route.request().method() !== 'POST' || lost) return route.continue();
        lost = true;
        await route.fetch();
        return route.fulfill({ status: 502, contentType: 'application/json', body: '{"error":"Bad gateway"}' });
    });
    await createButton(form).click();
    await expect(form.getByRole('alert').first()).toBeVisible();
    expect(await childrenOf(page)).toHaveLength(1);
    await leaveField(page);
    await createButton(form).click();
    await expect(steps(page)).toHaveCount(0);
    expect((await childrenOf(page)).map((goal) => goal.name)).toEqual(['Lost answer']);
});

test('a goal made with no signal shows at once and is saved on reconnect', async ({ page, context }) => {
    test.setTimeout(60_000);
    await openParent(page);
    await page.evaluate(() => navigator.serviceWorker.ready);
    const form = await startChild(page);
    await form.getByRole('textbox', { name: 'Name', exact: true }).fill('Made offline');
    await leaveField(page);
    await context.setOffline(true);
    await createButton(form).click();
    await expect(steps(page)).toHaveCount(0);
    await expect(page.getByRole('status').filter({ hasText: /will sync|saved on this device/ }).first()).toBeVisible();
    await context.setOffline(false);
    await expect.poll(async () => (await childrenOf(page)).map((goal) => goal.name), { timeout: 30_000 }).toEqual(['Made offline']);
});

test('a draft is only thrown away when you say so, and its buttons fit a narrow phone', async ({ page }, testInfo) => {
    if (testInfo.project.name === 'mobile') await page.setViewportSize({ width: 320, height: 640 });
    await openParent(page);
    let form = await startChild(page);
    // Untouched, it closes at once and returns to the parent.
    await leaveField(page);
    await form.getByRole('button', { name: 'Cancel', exact: true }).click();
    await expect(steps(page)).toHaveCount(0);
    form = await startChild(page);
    await form.getByRole('textbox', { name: 'Name', exact: true }).fill('Half written');
    await leaveField(page);

    const create = createButton(form);
    // Whole, in a phone's width or the desktop side pane's, with nothing else on top of it.
    await expect(create).toBeInViewport({ ratio: 1 });
    expect(await create.evaluate((element) => element.scrollWidth <= element.clientWidth
        && element.getBoundingClientRect().right <= element.closest('[data-compact-row]').parentElement.getBoundingClientRect().right)).toBe(true);
    const lines = await create.evaluate((element) => {
        const range = document.createRange();
        range.selectNodeContents(element);
        return new Set([...range.getClientRects()].map((box) => Math.round(box.top))).size;
    });
    expect(lines).toBe(1);
    // Equal shares for however many buttons there are.
    const footerWidths = () => createButton(form).evaluate((element) => [...element.closest('[data-compact-row]').children]
        .map((button) => Math.round(button.getBoundingClientRect().width)));
    const spread = (widths) => Math.max(...widths) - Math.min(...widths);
    expect(await footerWidths()).toHaveLength(3);
    expect(spread(await footerWidths())).toBeLessThanOrEqual(1);
    // The SMART badge starts under the goal's icon.
    const badge = await page.locator('[data-onboarding-target="smart-badge"]').last().boundingBox();
    const icon = await page.locator('[data-onboarding-target="smart-badge"]').last()
        .evaluate((element) => element.closest('[class*="metaPanel"]').previousElementSibling.firstElementChild.getBoundingClientRect().left);
    expect(Math.abs(badge.x - icon)).toBeLessThanOrEqual(1);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);

    await openStep(page, 'Activities');
    const add = form.getByRole('button', { name: /^Add Selected/ });
    await expect(add).toBeVisible();
    // Above the form's own footer, not under it.
    await expect.poll(async () => {
        const [bar, footer] = [await add.boundingBox(), await createButton(form).boundingBox()];
        return Boolean(bar && footer) && bar.y + bar.height <= footer.y;
    }).toBe(true);
    // The chevron keeps the corner beside the title.
    const [title, chevron, picker] = await Promise.all([
        form.getByRole('heading', { name: 'Available Activities & Groups' }).boundingBox(),
        form.getByRole('button', { name: 'Minimize activity selector' }).boundingBox(),
        page.locator('[data-parity-region="activity-picker"]').last().boundingBox(),
    ]);
    expect(chevron.y).toBeLessThan(title.y + title.height);
    expect(picker.x + picker.width - (chevron.x + chevron.width)).toBeLessThanOrEqual(20);
    if (process.env.GOAL_CREATE_SCREENSHOTS) await page.screenshot({ path: `${process.env.GOAL_CREATE_SCREENSHOTS}/web-activities-${testInfo.project.name}.png` });

    await page.keyboard.press('Escape');
    const ask = page.getByRole('dialog', { name: 'Discard this goal?' });
    await ask.getByRole('button', { name: 'Keep editing' }).click();
    await openStep(page, 'Sequence');
    await expect.poll(footerWidths).toHaveLength(2);
    expect(spread(await footerWidths())).toBeLessThanOrEqual(1);
    await openStep(page, 'Details');
    await expect(form.getByRole('textbox', { name: 'Name', exact: true })).toHaveValue('Half written');
    await page.keyboard.press('Escape');
    await ask.getByRole('button', { name: 'Discard', exact: true }).click();
    await expect(steps(page)).toHaveCount(0);
    expect(await childrenOf(page)).toHaveLength(0);
});

test('the fractal’s own goal can’t be deleted as an ordinary one', async ({ page }) => {
    const response = await page.request.delete(`/api/${root}/goals/${root}`, { headers });
    expect(response.status()).toBe(409);
    expect((await response.json()).code).toBe('root_goal_delete');
});
