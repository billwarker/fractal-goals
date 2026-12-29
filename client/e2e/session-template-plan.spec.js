import { deviceOf, expect, test } from './support/clock.js';
import { apiToken, openOrigin } from './support/session.js';

test('a planned duration shows in the session, and the session can replace its template with its plan', async ({ page }, testInfo) => {
    await openOrigin(page);
    const token = apiToken();
    const suffix = testInfo.project.name;
    const root = `browser-template-plan-root-${suffix}`;
    const api = (path, body, method = 'POST') => page.evaluate(async ({ url, body, method, token }) => {
        const response = await fetch(url, {
            method, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
            ...(body ? { body: JSON.stringify(body) } : {}),
        });
        if (!response.ok) throw new Error(`${url}: ${response.status} ${await response.text()}`);
        return response.json();
    }, { url: `/api/${root}/${path}`, body, method, token });

    const activity = await api('activities', {
        name: 'Planned squat', has_sets: true, has_metrics: true, metrics: [{ name: 'Weight', unit: 'kg' }],
    });
    const weight = activity.metric_definitions[0].id;
    const template = await api('session-templates', {
        name: 'Squat day',
        template_data: { sections: [{ name: 'Main', items: [{ type: 'activity', activity_definition_id: activity.id, name: activity.name }] }] },
    });

    // Plan 30 minutes and one set in the template builder.
    await page.goto(`/${root}/manage-session-templates`);
    await page.getByRole('button', { name: 'Edit template Squat day' }).or(page.getByText('Squat day', { exact: true })).first().click();
    const builder = page.getByRole('dialog');
    const duration = builder.getByLabel('Planned squat planned duration');
    if (!await duration.isVisible()) await builder.getByRole('button', { name: /plan/i }).first().click();
    await duration.fill('30m');
    await duration.press('Enter');
    await builder.getByRole('button', { name: '+ Add set' }).click();
    await builder.getByLabel('Set 1 planned Weight').fill('100');
    await builder.getByLabel('Set 1 planned Weight').press('Enter');
    await page.screenshot({ path: testInfo.outputPath('builder.png') });
    await builder.getByRole('button', { name: /^(Save|Update)/ }).click();
    await expect(builder).toHaveCount(0);

    const session = await api('sessions', { name: 'Squat day', template_id: template.id });
    await page.goto(`/${root}/session/${session.id}`);
    await expect(page.getByLabel('Target duration')).toHaveAttribute('placeholder', 'Plan 30m');
    await page.screenshot({ path: testInfo.outputPath('session.png') });
    const loggedWeight = page.getByRole('textbox', { name: 'Weight', exact: true });
    await loggedWeight.fill('105');
    await loggedWeight.press('Enter');

    // Overwrite straight away: the edit just typed must be in the template.
    if (deviceOf(testInfo) === 'mobile') await page.getByRole('button', { name: 'Details', exact: true }).first().click();
    await page.getByRole('button', { name: 'Options', exact: true }).click();
    const options = page.getByRole('dialog', { name: 'Session Options' });
    await options.getByRole('button', { name: 'Update', exact: true }).click();
    await expect(options.getByLabel('Include the plan')).toBeChecked();
    await expect(options.getByText(/“Squat day”/)).toBeVisible();
    await page.screenshot({ path: testInfo.outputPath('confirm.png') });
    await options.getByRole('button', { name: 'Replace Template' }).click();
    await expect(options).toHaveCount(0);

    const saved = await api(`session-templates/${template.id}`, null, 'GET');
    expect(saved.name).toBe('Squat day');
    expect(saved.template_data.sections[0].items[0].prescription).toEqual({
        schema: 1, duration_seconds: 1800,
        sets: [{ metrics: [{ metric_id: weight, split_id: null, value: 105 }], notes: null }],
    });
});
