// Captures mobile web screens on scripts/browser_test_server.py (8012) as the sweep's showcase user. See parity-capture.sh.
// Resolved from client/ (the working directory), where Playwright is installed.
import { createRequire } from 'node:module';
const { chromium } = createRequire(`${process.cwd()}/`)('@playwright/test');
const out = process.argv[2];
const pages = process.argv.slice(3);
const browser = await chromium.launch();
const context = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, deviceScaleFactor: 3, colorScheme: 'light' });
const page = await context.newPage();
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
