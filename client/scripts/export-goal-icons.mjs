#!/usr/bin/env node
// Writes the impossible-figure goal icons (src/components/atoms/goalIcons/illusionShapes.js) as data for
// the iPhone app (apple/FractalKit/Sources/FractalDesign/GoalIcons.json), so it draws exactly the web's
// geometry. `--check` fails if the committed file is stale.
import fs from 'node:fs';
import { registerHooks } from 'node:module';
import path from 'node:path';

import { clientRoot } from './lib/designTokens.mjs';

// The client's modules import without extensions, as Vite allows.
registerHooks({
    resolve(specifier, context, next) {
        try {
            return next(specifier, context);
        } catch (error) {
            if (!specifier.startsWith('.')) throw error;
            return next(`${specifier}.js`, context);
        }
    },
});
const { ILLUSION_SHAPE_OPTIONS, getIllusionShape } = await import('../src/components/atoms/goalIcons/illusionShapes.js');

const target = path.join(clientRoot, '..', 'apple/FractalKit/Sources/FractalDesign/GoalIcons.json');
const icons = {
    source: 'client/src/components/atoms/goalIcons/illusionShapes.js (npm run export:tokens)',
    illusions: Object.fromEntries(ILLUSION_SHAPE_OPTIONS.map(({ value, label }) => [value, { label, ...getIllusionShape(value) }])),
};
const text = `${JSON.stringify(icons)}\n`;

if (process.argv.includes('--check')) {
    if ((fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '') !== text) {
        console.error('apple/FractalKit/Sources/FractalDesign/GoalIcons.json is stale: run ./run-tests.sh sync-generated');
        process.exit(1);
    }
    console.log('Goal icons for the iPhone app are current.');
} else {
    fs.writeFileSync(target, text);
    console.log(`Wrote ${path.relative(path.join(clientRoot, '..'), target)}`);
}
