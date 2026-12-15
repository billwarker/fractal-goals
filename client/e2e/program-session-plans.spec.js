import { deviceOf, expect, test } from './support/clock.js';
import { openOrigin } from './support/session.js';

async function selectTodayAndNextWeek(page, today) {
    const rails = page.getByRole('list', { name: /^(Left|Right) column dates$/ });
    await rails.first().getByRole('button', { name: /today/ }).click();
    const nextDate = new Date(`${today}T12:00:00Z`);
    nextDate.setUTCDate(nextDate.getUTCDate() + 7);
    const nextLabel = nextDate.toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
    await rails.last().getByRole('button', { name: new RegExp(`^${nextLabel}`) }).click();
}

// Uses the "Browser Planning" fractal: a weekly "Upper A" day on today's weekday with a
// set-based "Bench Day" template, and no active session.
test('program a dated plan, see it as next week\'s hints, and see it in the session', async ({ page }, testInfo) => {
    const suffix = testInfo.project.name;
    const device = deviceOf(testInfo);
    const rootId = `browser-plan-root-${suffix}`;
    const today = new Date().toISOString().slice(0, 10);
    await page.addInitScript(() => localStorage.setItem('fractal_timezone_preference', 'UTC'));
    await openOrigin(page);

    await page.goto(`/${rootId}/programs`);
    await page.getByRole('tab', { name: 'Days' }).click();
    // Comparing two dates is a side-pane toggle (a sheet on phones).
    if (device === 'mobile') await page.getByRole('button', { name: 'Show Sidebar' }).click();
    await page.getByRole('button', { name: 'Compare two days' }).click();
    if (device === 'mobile') await page.getByRole('button', { name: 'Collapse', exact: true }).click();
    await selectTodayAndNextWeek(page, today);
    // Today is the latest program day; next week's sits beside it.
    const cards = page.getByRole('article', { name: /^Bench Day plan/ });
    await expect(cards).toHaveCount(2);
    const card = cards.first();
    await expect(card).toContainText('Template default');
    const benchKey = `[data-align-key$="|a:browser-plan-bench-${suffix}#0"]`;
    const bench = card.locator(benchKey);

    // Week 1: two planned sets at 100 kg.
    await bench.getByRole('button', { name: '+ Add set' }).click();
    const firstWeight = bench.getByLabel('Set 1 planned Weight');
    await firstWeight.fill('100');
    await firstWeight.press('Enter');
    await bench.getByRole('button', { name: '+ Add set' }).click();

    // Picking a set scopes the note and tags to it: its highlight stays inside the set table
    // (nothing clipped), and its tag button sits just left of its remove button.
    await bench.getByRole('button', { name: 'Set 1', exact: true }).click();
    await expect(bench.getByLabel('Note for Bench Press · Set 1')).toBeVisible();
    const [table, selectedSet, setTag, setRemove] = await Promise.all([
        bench.getByRole('group', { name: 'Planned sets' }),
        bench.locator('[data-scope-row][data-selected="true"]'),
        bench.getByRole('group', { name: 'Set tags' }).getByRole('button', { name: 'Add tag' }),
        bench.getByRole('button', { name: 'Remove planned set 1' }),
    ].map((locator) => locator.boundingBox()));
    // On a phone the selection border reaches out by --spacing-xs (4px) each side, so set labels line up
    // with the activity row above; the table doesn't clip there (PrescriptionEditor.module.css).
    const bleed = suffix === 'mobile' ? 4 : 0;
    expect(selectedSet.x).toBeGreaterThanOrEqual(table.x - bleed - 0.5);
    expect(selectedSet.x + selectedSet.width).toBeLessThanOrEqual(table.x + table.width + bleed + 0.5);
    if (suffix === 'mobile') {
        // A one-metric set keeps its row compact on a phone, as on iOS: its tags go on the line below.
        expect(setTag.y).toBeGreaterThanOrEqual(setRemove.y + setRemove.height - 0.5);
    } else {
        expect(setTag.x + setTag.width).toBeLessThanOrEqual(setRemove.x);
        expect(Math.abs((setTag.y + setTag.height / 2) - (setRemove.y + setRemove.height / 2))).toBeLessThanOrEqual(2);
    }
    // Clicking the activity's own container scopes back to the whole activity.
    await bench.getByText('Bench Press', { exact: true }).click();
    await expect(bench.getByLabel('Coaching note for Bench Press')).toBeVisible();

    await card.getByRole('button', { name: 'Save plan' }).click();
    await expect(card).toContainText('Planned');

    // Next week, in the neighbouring column, is still the template; week 1 is only a reference.
    const nextCard = cards.nth(1);
    await expect(nextCard).toContainText('Template default');
    await expect(nextCard.locator(benchKey).getByLabel('Set 1 planned Weight')).toHaveCount(0);
    // A set added next week shows week 1's value as a placeholder hint.
    await nextCard.locator(benchKey).getByRole('button', { name: '+ Add set' }).click();
    await expect(nextCard.locator(benchKey).getByLabel('Set 1 planned Weight')).toHaveAttribute('placeholder', '100');

    if (device === 'desktop') {
        // Another set on next week's Bench Press makes that card taller; the Barbell Row rows
        // below still line up side by side.
        await nextCard.locator(benchKey).getByRole('button', { name: '+ Add set' }).click();
        const rowKey = `[data-align-key$="|a:browser-plan-row-${suffix}#0"]`;
        await expect(async () => {
            const [left, right] = await Promise.all([card, nextCard].map((plan) => plan.locator(rowKey).boundingBox()));
            expect(Math.abs(left.y - right.y)).toBeLessThanOrEqual(1);
        }).toPass();
        await nextCard.getByRole('button', { name: 'Discard' }).click();
    }


    // Today's session executes the plan; the planned value is a reference beside the input.
    await page.goto(
        `/${rootId}/create-session?program_id=browser-plan-program-${suffix}`
        + `&program_day_id=browser-plan-day-${suffix}&date=${today}&template_id=browser-plan-template-${suffix}`,
    );
    await page.getByRole('button', { name: 'Create Session' }).first().click();
    await expect(page).toHaveURL(new RegExp(`/${rootId}/session/`));
    const planChips = page.getByText('(plan 100)', { exact: true });
    await expect(planChips).toHaveCount(2);

    const weightInput = page.locator('input[inputmode="decimal"]').first();
    await weightInput.fill('95');
    await weightInput.press('Enter');
    // Set 1 is now under plan; set 2 is still waiting for a value.
    await expect(page.getByTitle('Planned 100 · under plan')).toHaveCount(1);
    await expect(page.getByTitle('Planned 100', { exact: true })).toHaveCount(1);

    // Back on the Days tab, today's template shows the session that is completing it, as on
    // the Sessions page, beside next week's plan.
    if (device === 'desktop') {
        await page.goto(`/${rootId}/programs`);
        await page.getByRole('tab', { name: 'Days' }).click();
        await page.getByRole('button', { name: 'Compare two days' }).click();
        await selectTodayAndNextWeek(page, today);
        const sessionCard = page.getByRole('article', { name: 'Bench Day session' });
        const nextPlan = page.getByRole('article', { name: /^Bench Day plan/ });
        await expect(sessionCard).toHaveCount(1);
        await expect(nextPlan).toHaveCount(1);
        // The session's Barbell Row lines up with the same activity in next week's plan.
        const rowKey = `[data-align-key$="|a:browser-plan-row-${suffix}#0"]`;
        await expect(async () => {
            const [left, right] = await Promise.all([sessionCard, nextPlan].map((card) => card.locator(rowKey).boundingBox()));
            expect(Math.abs(left.y - right.y)).toBeLessThanOrEqual(1);
        }).toPass();
    }
});
