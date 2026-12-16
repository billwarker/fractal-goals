// The showcase account's signed-in browser state, shared by every audit that opens the app as it: the visual
// sweep (e2e/sweep/auth.setup.js), the surface recipes and the parity captures. A saved state is reused while
// it's still signed in; only when it isn't does an audit sign in, and it saves the state for the next one.
import fs from 'node:fs';
import path from 'node:path';

import { clientRoot } from './designTokens.mjs';

export const SESSION_FILE = path.join(clientRoot, 'sweep-results', '.auth.json');

/** The saved state for a server: the default one's, or one per port, so two test servers don't keep signing
 * each other's audits out. */
export function sessionFile(base = '') {
    const port = base ? new URL(base).port : '';
    return !port || port === '8012' ? SESSION_FILE : path.join(clientRoot, 'sweep-results', `.auth.${port}.json`);
}
const SIGNED_IN = 'Play jazz guitar at a jam session';

/** Signs in on the sign-in page, as the sweep does. */
export async function signIn(page, base = '') {
    await page.goto(`${base}/`);
    await page.getByText('LOG IN', { exact: true }).click();
    await page.getByLabel('Username or Email').fill('sweep_admin');
    await page.getByLabel('Password', { exact: true }).fill('SweepAdmin123!');
    await page.getByRole('button', { name: 'LOG IN', exact: true }).click();
    await page.getByText(SIGNED_IN).first().waitFor({ timeout: 60_000 });
}

/** Whether the saved state still opens the app signed in. */
export async function stillSignedIn(page, base = '') {
    await page.goto(`${base}/`);
    return page.getByText(SIGNED_IN).first().waitFor({ timeout: 8_000 }).then(() => true, () => false);
}

/** A browser context signed in as the showcase account: the saved state when it still works. */
export async function showcaseContext(browser, base, options = {}) {
    const file = sessionFile(base);
    if (fs.existsSync(file)) {
        const context = await browser.newContext({ ...options, storageState: file });
        const page = await context.newPage();
        if (await stillSignedIn(page, base)) return { context, page };
        await context.close();
    }
    const context = await browser.newContext(options);
    const page = await context.newPage();
    await signIn(page, base);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    await context.storageState({ path: file });
    return { context, page };
}
