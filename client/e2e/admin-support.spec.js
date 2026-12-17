import { expect, test } from '@playwright/test';

// An admin viewing browser_user's fractal read-only (blueprints/support_access.py,
// src/support/). Read-write writes are covered by tests/integration/test_support_access.py:
// writing here would change the fixture fractal the other desktop specs share.
test.use({ storageState: { cookies: [], origins: [] } });

const VIEWED_ROOT = 'browser-root-desktop';

async function signInAsAdmin(page) {
    await page.goto('/');
    await page.getByText('LOG IN', { exact: true }).click();
    await page.getByLabel('Username or Email').fill('sweep_admin');
    await page.getByLabel('Password', { exact: true }).fill('SweepAdmin123!');
    await page.getByRole('button', { name: 'LOG IN', exact: true }).click();
    await expect(page.getByText('Play jazz guitar at a jam session').first()).toBeVisible();
}

async function persistedKeysFor(page, rootId) {
    return page.evaluate((root) => new Promise((resolve) => {
        const request = indexedDB.open('fractal-offline-kv', 1);
        request.onupgradeneeded = () => request.result.createObjectStore('kv');
        request.onsuccess = () => {
            const keys = request.result.transaction('kv').objectStore('kv').getAllKeys();
            keys.onsuccess = () => resolve(keys.result.map(String).filter((key) => key.includes(root)));
            keys.onerror = () => resolve([]);
        };
        request.onerror = () => resolve([]);
    }), rootId);
}

test('an admin browses another account read-only and leaves without a trace', async ({ page }) => {
    await signInAsAdmin(page);
    await page.goto('/admin');
    await page.getByRole('tab', { name: 'users', exact: true }).click();
    await page.getByPlaceholder('Search users').fill('browser_user');
    const userRow = page.getByRole('row').filter({ hasText: 'browser_user' }).first();
    await userRow.getByRole('button', { name: '+' }).click();
    // The fractals table sits inside the user's row: take the fractal cell's own row.
    const fractalRow = page.getByRole('cell', { name: 'Browser Practice desktop', exact: true }).locator('xpath=..');
    await fractalRow.getByRole('button', { name: 'Read', exact: true }).click();

    const banner = page.getByTestId('support-banner');
    await expect(page).toHaveURL(new RegExp(`/${VIEWED_ROOT}/goals$`));
    await expect(banner).toContainText('@browser_user');
    await expect(banner).toContainText('read-only');
    await expect(page.locator('.react-flow__node').first()).toBeVisible();
    // Read-only shows no way to change anything.
    await expect(page.getByText(/^\+ Add /)).toHaveCount(0);
    await expect(page.getByText('+ ADD SESSION')).toHaveCount(0);

    // In-app navigation keeps the session (it used to fall back to the admin's own identity).
    await page.getByRole('link', { name: 'SESSIONS', exact: true }).click();
    await page.getByRole('button', { name: 'Manage Session Templates' }).click();
    await expect(page).toHaveURL(new RegExp(`/${VIEWED_ROOT}/manage-session-templates$`));
    await expect(page.getByText('Failed to load templates')).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Create (Your First )?Template/ })).toHaveCount(0);
    await expect(banner).toBeVisible();

    await page.getByRole('link', { name: 'PROGRAMS', exact: true }).click();
    await expect(page).toHaveURL(new RegExp(`/${VIEWED_ROOT}/programs`));
    await expect(banner).toBeVisible();

    // A reload keeps the session in this tab.
    await page.reload();
    await expect(page.getByTestId('support-banner')).toBeVisible();

    // Nothing of the viewed account is kept on the admin's device.
    expect(await persistedKeysFor(page, VIEWED_ROOT)).toEqual([]);

    await page.getByTestId('support-banner').getByRole('button', { name: 'Exit' }).click();
    await expect(page).toHaveURL(/\/admin$/);
    await expect(page.getByTestId('support-banner')).toHaveCount(0);
    expect(await page.evaluate(() => window.sessionStorage.getItem('support-session'))).toBeNull();
});
