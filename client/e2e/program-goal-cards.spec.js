import { deviceOf, expect, test } from './support/clock.js';
import { apiToken, openOrigin } from './support/session.js';

const iso = (offset) => new Date(Date.now() + offset * 86_400_000).toISOString().slice(0, 10);
const shoot = (page, name) => (process.env.GOAL_CARDS_SHOTS
    ? page.screenshot({ path: `${process.env.GOAL_CARDS_SHOTS}-${name}.png` }) : undefined);

// Adds its own goals to the "Browser Planning" fractal and removes them again.
test('a day shows its due, completed and review goals, and a missed deadline is settled by a review', async ({ page }, testInfo) => {
    test.setTimeout(90_000);
    page.setDefaultTimeout(15_000);
    const suffix = testInfo.project.name;
    const root = `browser-plan-root-${suffix}`;
    const today = iso(0);
    const yesterday = iso(-1);
    const errors = [];
    page.on('pageerror', (error) => errors.push(error.message));
    await page.addInitScript(() => localStorage.setItem('fractal_timezone_preference', 'UTC'));
    await openOrigin(page);
    const headers = { Authorization: `Bearer ${await apiToken()}` };
    const create = async (name, data) => {
        const response = await page.request.post(`/api/${root}/goals`, { headers, data: { name, type: 'LongTermGoal', parent_id: root, ...data } });
        expect(response.ok(), await response.text()).toBeTruthy();
        return response.json();
    };
    const update = async (id, data) => {
        const response = await page.request.put(`/api/${root}/goals/${id}`, { headers, data });
        expect(response.ok(), await response.text()).toBeTruthy();
    };
    const { id: missed, level_id: levelId } = await create('Learn the solo', { deadline: yesterday });
    const { id: split } = await create('Write an album', { deadline: yesterday });
    const { id: done } = await create('Buy a metronome', { deadline: iso(5) });
    const { id: reviewed } = await create('Play in a band', {});
    // The test account's Long Term level has no reviews; a yearly default leaves the other goals with none due.
    const level = await page.request.put(`/api/goal-levels/${levelId}`, {
        headers, data: { uses_reviews: true, review_cadence_value: 1, review_cadence_unit: 'years' },
    });
    expect(level.ok(), await level.text()).toBeTruthy();
    // Editing a shared level edits the account's own copy of it, which the goal has to be on.
    const { id: ownLevelId } = await level.json();
    if (ownLevelId !== levelId) {
        const converted = await page.request.patch(`/api/${root}/goals/${reviewed}/convert-level`, { headers, data: { level_id: ownLevelId } });
        expect(converted.ok(), await converted.text()).toBeTruthy();
    }
    await update(reviewed, { started_at: iso(-7), review_cadence_value: 1, review_cadence_unit: 'weeks' });
    const completed = await page.request.patch(`/api/${root}/goals/${done}/complete`, { headers, data: { completed: true } });
    expect(completed.ok(), await completed.text()).toBeTruthy();

    const openDay = async (date) => {
        await page.locator(`.fc-daygrid-day[data-date="${date}"] .fc-daygrid-day-number`).click();
    };
    const region = (name) => page.getByRole('region', { name, exact: true });

    try {
        await page.goto(`/${root}/programs`);
        await openDay(today);
        await expect(region('Goals completed on this date')).toContainText('Buy a metronome');
        await expect(region('Goals due on this date')).toHaveCount(0);
        const review = region('Goal reviews on this date').getByRole('button', { name: 'Review Play in a band' });
        // The mobile sheet slides in, and its content is replaced once the day's details load.
        await expect(async () => { await review.scrollIntoViewIfNeeded({ timeout: 1000 }); }).toPass();
        await shoot(page, `${suffix}-day`);
        if (deviceOf(testInfo) === 'mobile') {
            await expect(async () => { expect((await review.boundingBox()).height).toBeGreaterThanOrEqual(44); }).toPass({ timeout: 5000 });
        }
        await review.click();
        // A review that is simply due asks nothing about a deadline.
        const reviewing = page.getByRole('dialog', { name: 'Play in a band' });
        await expect(reviewing.getByRole('form', { name: 'Review Play in a band' })).toBeVisible();
        await expect(reviewing.getByRole('radio')).toHaveCount(0);
        // The attach menu shows whole: the modal's edge once cut it off.
        await reviewing.getByRole('button', { name: 'Attach pictures, video or audio' }).click();
        const attachMenu = page.getByRole('menu', { name: 'Attach from' });
        await expect(attachMenu.getByRole('menuitem')).toHaveCount(2);
        await shoot(page, `${suffix}-attach`);
        expect(await attachMenu.evaluate((menu) => {
            const { left, right, top, bottom } = menu.getBoundingClientRect();
            return [[left, top], [right, top], [left, bottom], [right, bottom]].every(([x, y]) => menu.contains(
                document.elementFromPoint(x === left ? x + 8 : x - 8, y === top ? y + 8 : y - 8),
            ));
        })).toBe(true);
        const chooser = page.waitForEvent('filechooser');
        await attachMenu.getByRole('menuitem', { name: /From this device/ }).click();
        await chooser;
        await expect(attachMenu).toHaveCount(0);

        // Move the deadline.
        await page.goto(`/${root}/programs`);
        await openDay(yesterday);
        await region('Goals due on this date').getByRole('button', { name: /Learn the solo/ }).click();
        const goal = page.getByRole('dialog', { name: 'Learn the solo' });
        const banner = goal.getByRole('region', { name: 'Deadline missed' });
        await expect(banner).toContainText('1 day overdue');
        await shoot(page, `${suffix}-banner`);
        await banner.getByRole('button', { name: 'Review' }).click();
        await goal.getByRole('radio', { name: 'Move the deadline' }).check();
        await goal.getByLabel('New deadline').fill(iso(3));
        await goal.getByRole('button', { name: 'At risk' }).click();
        await shoot(page, `${suffix}-form`);
        await goal.getByRole('button', { name: 'Save review' }).click();
        await expect(goal.getByRole('form')).toHaveCount(0);
        await expect(banner).toHaveCount(0);
        const moved = await (await page.request.get(`/api/${root}/goals/${missed}`, { headers })).json();
        expect(moved.deadline.slice(0, 10)).toBe(iso(3));
        expect(moved.last_reviewed_at.slice(0, 10)).toBe(today);

        // Break it into child goals: the review is saved, then the create form opens under the goal.
        await page.goto(`/${root}/programs`);
        await openDay(yesterday);
        await region('Goals due on this date').getByRole('button', { name: /Write an album/ }).click();
        const album = page.getByRole('dialog', { name: 'Write an album' });
        await album.getByRole('region', { name: 'Deadline missed' }).getByRole('button', { name: 'Review' }).click();
        await album.getByRole('radio', { name: /Break into child goals/ }).check();
        await album.getByLabel('What would you change?').fill('One song at a time');
        // On a phone the footer gives its room to the keyboard while a field is being typed in.
        await album.getByLabel('What would you change?').blur();
        await album.getByRole('button', { name: 'Save review' }).click();
        const creating = page.getByRole('dialog', { name: 'New goal' });
        await expect(creating).toBeVisible();
        await expect(creating).toContainText('Write an album');
        const settled = await (await page.request.get(`/api/${root}/goals/${split}`, { headers })).json();
        expect(settled.deadline.slice(0, 10)).toBe(yesterday);
        expect(settled.last_reviewed_at).toBeTruthy();
        expect(errors).toEqual([]);
    } finally {
        for (const id of [missed, split, done, reviewed]) {
            await page.request.delete(`/api/${root}/goals/${id}`, { headers });
        }
    }
});
