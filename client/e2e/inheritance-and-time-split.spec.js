import { expect, test } from '@playwright/test';

// planning/inheritance-and-flowtree-time-2026-12.md: the FlowTree's time split and edge details, and Goal
// Details' "Logged one-off", on the fixture fractal scripts/browser_test_server.py `_seed_time_split` writes:
// Front Lever 45 min, Handstand Press 15 min, and 5 min of Walks linked one-off to Press Singles, which rolls up
// into Handstand Press's branch: a 45 : 20 split, 69% / 31%.
const suffixOf = (testInfo) => (testInfo.project.name.startsWith('desktop') ? testInfo.project.name.replace(/-late$/, '') : testInfo.project.name);

test('each edge shows its share of its siblings\' time, with details on hover or tap', async ({ page }, testInfo) => {
    const errors = [];
    page.on('pageerror', (error) => errors.push(error.message));
    const suffix = suffixOf(testInfo);
    await page.goto(`/browser-time-split-root-${suffix}/goals`);

    const lever = page.getByRole('button', { name: /^Time split for Front Lever: 69% of Browser Time Split/ });
    const press = page.getByRole('button', { name: /^Time split for Handstand Press: 31% of Browser Time Split/ });
    await expect(lever).toBeVisible();
    // The edges themselves stay out of the accessibility tree; the labels are the way in.
    await expect(page.getByRole('button', { name: /^Edge from / })).toHaveCount(0);
    await expect(press).toBeVisible();
    // An only child's share is always 100%, so Press Singles' edge has no label.
    await expect(page.getByRole('button', { name: /^Time split for Press Singles/ })).toHaveCount(0);

    if (testInfo.project.name === 'mobile') {
        await lever.tap();
    } else {
        await lever.hover();
    }
    const details = page.getByRole('tooltip', { name: 'Front Lever activity time' });
    await expect(details).toContainText('45m of activity in the last 7 days');
    await expect(details).toContainText('69% of Browser Time Split');
    await expect(details).toContainText('Last activity yesterday');
    await page.screenshot({ path: testInfo.outputPath('flowtree-edge-details.png') });
    expect(errors).toEqual([]);
});

test('one-off links show read-only under "Logged one-off" on the goal and its ancestors', async ({ page }, testInfo) => {
    const suffix = suffixOf(testInfo);
    const openActivities = async (goalKey) => {
        await page.goto(`/browser-time-split-root-${suffix}/goals?goal=browser-time-split-${goalKey}-${suffix}`);
        await page.getByRole('tab', { name: 'Activities', exact: true }).filter({ visible: true }).first().click();
        return page.getByRole('region', { name: 'Logged one-off' });
    };

    const onGoal = await openActivities('singles');
    await expect(onGoal).toContainText('Walks');
    await expect(onGoal).toContainText('one-off · 1 time');
    await expect(onGoal.getByRole('button')).toHaveCount(0);

    const above = await openActivities('press');
    await expect(above).toContainText('Walks');
    await expect(above).toContainText('one-off · from Press Singles');
});
