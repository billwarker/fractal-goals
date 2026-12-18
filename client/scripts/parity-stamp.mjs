#!/usr/bin/env node
/**
 * Records that the iPhone matches a web component as it is now: sets the catalogue entry's `verified`
 * to today's web fingerprint, which the cross-platform gate (apple/scripts/check-components.mjs --since)
 * accepts. Run it only after checking the screen side by side (apple/scripts/parity-capture.sh) or its
 * recipe (npm run parity:surfaces); primitives are stamped by `npm run parity:diff -- --update` instead.
 *
 *   node scripts/parity-stamp.mjs flowTree/FlowTreeNode goals/GoalsPage [--method side-by-side]
 */
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';

import { buildCatalog, CATALOG, root } from './catalog-components.mjs';

const args = process.argv.slice(2);
const methodIndex = args.indexOf('--method');
const method = methodIndex >= 0 ? args[methodIndex + 1] : 'side-by-side';
const ids = args.filter((arg, index) => !arg.startsWith('--') && index !== methodIndex + 1);
if (!ids.length) {
    console.error('Usage: node scripts/parity-stamp.mjs <component id>… [--method side-by-side|recipe]');
    process.exit(1);
}

const current = buildCatalog().components;
const stored = JSON.parse(readFileSync(CATALOG, 'utf8'));
const commit = execFileSync('git', ['rev-parse', '--short=12', 'HEAD'], { cwd: root }).toString().trim();
const date = new Date().toISOString().slice(0, 10);
for (const id of ids) {
    const entry = stored.components[id];
    if (!entry || !current[id]) {
        console.error(`✗ ${id} is not in the catalogue (run node scripts/catalog-components.mjs first)`);
        process.exit(1);
    }
    if (!entry.native && !entry.coveredBy && entry.layer !== 'screen') {
        console.error(`✗ ${id} names no iPhone view: set its \`native\` (or \`coveredBy\`) before stamping it`);
        process.exit(1);
    }
    entry.webHash = current[id].webHash;
    entry.verified = { webHash: current[id].webHash, commit, method, date };
    console.log(`Stamped ${id} as matched at ${current[id].webHash}`);
}
writeFileSync(CATALOG, `${JSON.stringify(stored, null, 2)}\n`);
