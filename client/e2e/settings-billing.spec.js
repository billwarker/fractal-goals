import { expect, test } from '@playwright/test';

const noHorizontalScroll = (page) => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1);

const FREE = {
    tier: 'free', can_subscribe: true, can_manage: false,
    prices: [{ interval: 'month', amount: 500, currency: 'usd' }, { interval: 'year', amount: 4800, currency: 'usd' }],
    paid_limits: { fractals: 10, goals: 1000, sessions: 5000 },
    subscription: { status: 'none', interval: null, period_end: null, ends_at: null },
};
const PAID = {
    ...FREE, tier: 'paid', can_subscribe: false, can_manage: true,
    subscription: { status: 'active', interval: 'month', period_end: '2027-01-30T15:00:00Z', ends_at: null },
};

const planPanel = (page) => page.getByRole('dialog', { name: 'Settings' }).getByRole('region', { name: 'Plan' });

test('nothing is for sale while the billing flag is off', async ({ page }) => {
    const plan = page.waitForResponse('**/api/billing');
    await page.goto('/?settings=account');
    expect((await (await plan).json()).can_subscribe).toBe(false);
    await expect(planPanel(page)).toContainText('Subscription:');
    await expect(planPanel(page).getByRole('button')).toHaveCount(0);
});

test('upgrading goes to Stripe, and coming back confirms the payment', async ({ page }) => {
    let current = FREE;
    await page.route('**/api/billing', (route) => route.fulfill({ json: current }));
    await page.route('**/api/billing/checkout', (route) => route.fulfill({
        json: { url: `${new URL(page.url()).origin}/?settings=account&billing=success&bought=${route.request().postDataJSON().interval}` },
    }));

    await page.goto('/?settings=account');
    const panel = planPanel(page);
    await expect(panel).toContainText('10 fractals, 1,000 goals and 5,000 sessions');
    expect(await noHorizontalScroll(page)).toBe(true);
    await test.info().attach('upgrade', { body: await page.screenshot(), contentType: 'image/png' });
    await panel.getByRole('radio', { name: /US\$48 a year/ }).check();
    await panel.getByRole('button', { name: 'Upgrade to Paid' }).click();

    await expect(page).toHaveURL(/bought=year/);
    await expect(panel).toContainText('Confirming your payment…');
    await expect(panel.getByRole('button', { name: 'Upgrade to Paid' })).toHaveCount(0);
    await expect(page).not.toHaveURL(/billing=/);
    current = PAID;
    await expect(panel).toContainText('You now have the Paid plan');
    await expect(panel).toContainText('Renews Jan 30, 2027 · billed monthly');
    await expect(panel.getByRole('button', { name: 'Manage billing' })).toBeVisible();
    expect(await noHorizontalScroll(page)).toBe(true);
    await test.info().attach('confirmed', { body: await page.screenshot(), contentType: 'image/png' });
});

test('a failed payment asks for a new card', async ({ page }) => {
    await page.route('**/api/billing', (route) => route.fulfill({
        json: { ...PAID, subscription: { ...PAID.subscription, status: 'past_due' } },
    }));
    await page.goto('/?settings=account');
    await expect(planPanel(page)).toContainText('Your last payment didn’t go through');
    await expect(planPanel(page).getByRole('button', { name: 'Update payment' })).toBeVisible();
    await test.info().attach('past-due', { body: await page.screenshot(), contentType: 'image/png' });
});
