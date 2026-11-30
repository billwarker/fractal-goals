import fs from 'node:fs';

import { test } from '@playwright/test';
import { AUTH_STATE } from './manifest.js';
import { signIn, stillSignedIn } from '../../scripts/lib/showcaseSession.mjs';

// Logs the sweep's admin user in once and saves the state every sweep project (and the parity audits) reuse;
// a saved state that still signs in is kept, so runs don't sign in again.
test('log in the sweep user', async ({ browser, page }) => {
    if (fs.existsSync(AUTH_STATE)) {
        const saved = await browser.newContext({ storageState: AUTH_STATE });
        const signedIn = await stillSignedIn(await saved.newPage());
        await saved.close();
        if (signedIn) return;
    }
    await signIn(page);
    await page.context().storageState({ path: AUTH_STATE });
});
