/**
 * Writes a shared fixture under tests/fixtures/, or with `--check` (or FIXTURE_CHECK=1, for exporters
 * piped through esbuild into `node --input-type=module`) fails if the committed file differs from what
 * the web's helpers produce now, so a change to a ported helper can't land without its cases.
 */
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { relative, resolve } from 'node:path';

export const checking = process.argv.includes('--check') || process.env.FIXTURE_CHECK === '1';

export function writeFixture(root, name, value) {
    const target = resolve(root, 'tests/fixtures', name);
    const text = typeof value === 'string' ? value : `${JSON.stringify(value, null, 2)}\n`;
    if (!checking) {
        writeFileSync(target, text);
        return;
    }
    const current = existsSync(target) ? readFileSync(target, 'utf8') : '';
    if (current !== text) {
        console.error(`✗ ${relative(root, target)} is stale: rerun the exporter that writes it and commit the result.`);
        process.exitCode = 1;
    }
}
