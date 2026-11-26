// Captures mobile web screens on scripts/browser_test_server.py (8012) as the sweep's showcase user. See parity-capture.sh.
// Resolved from client/ (the working directory), where Playwright is installed.
import { createRequire } from 'node:module';
const { chromium } = createRequire(`${process.cwd()}/`)('@playwright/test');
const out = process.argv[2];
const pages = process.argv.slice(3);
const browser = await chromium.launch();
const context = await browser.newContext({ viewport: { width: Number(process.env.PARITY_WIDTH || 390), height: Number(process.env.PARITY_HEIGHT || 844) }, isMobile: true, hasTouch: true, deviceScaleFactor: 3, colorScheme: process.env.PARITY_THEME || 'light' });
const page = await context.newPage();
// The theme is the account's appearance setting; pin it per capture as the sweep does (sweep.spec.js).
const theme = process.env.PARITY_THEME || 'light';
await page.route('**/api/auth/me', async (route) => {
  const response = await route.fetch();
  const body = await response.json().catch(() => null);
  if (body?.preferences) delete body.preferences.appearance;
  await route.fulfill({ response, json: body ?? undefined });
});
await page.route('**/api/auth/preferences', (route) => route.fulfill({ status: 204, body: '' }));
await page.addInitScript((mode) => {
  localStorage.setItem('theme', mode);
  localStorage.setItem('theme-preference', JSON.stringify({ mode }));
}, theme);
await page.goto('http://127.0.0.1:8012/');
await page.getByText('LOG IN', { exact: true }).click();
await page.getByLabel('Username or Email').fill('sweep_admin');
await page.getByLabel('Password', { exact: true }).fill('SweepAdmin123!');
await page.getByRole('button', { name: 'LOG IN', exact: true }).click();
await page.getByText('Play jazz guitar at a jam session').first().waitFor();
await page.screenshot({ path: `${out}/web-selection.png` });
for (const name of pages) {
  await page.goto(`http://127.0.0.1:8012/sweep-showcase-root/${name}`);
  await page.waitForLoadState('networkidle');
  await page.waitForTimeout(1500);
  await page.screenshot({ path: `${out}/web-${name}.png` });
}
await browser.close();
