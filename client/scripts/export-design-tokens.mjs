#!/usr/bin/env node
// Writes the design tokens the iPhone app uses (apple/FractalKit/Sources/FractalDesign/Tokens.json):
// every colour in both themes, resolved exactly as the contrast gate resolves it, plus spacing, radii,
// type sizes, line heights and weights in points. `--check` fails if the committed file is stale.
import fs from 'node:fs';
import path from 'node:path';

import { clientRoot, parseColor, resolve, themes, toHex } from './lib/designTokens.mjs';

const target = path.join(clientRoot, '..', 'apple/FractalKit/Sources/FractalDesign/Tokens.json');
const name = (token) => token.replace(/^--/, '');
const sorted = (entries) => Object.fromEntries(entries.sort(([left], [right]) => left.localeCompare(right)));

function colors(theme) {
    return sorted(Object.keys(themes[theme]).flatMap((token) => {
        const color = parseColor(resolve(themes[theme], themes[theme][token]));
        if (!color) return [];
        const [r, g, b, alpha] = color;
        return [[name(token), `${toHex([r, g, b])}${Math.round(alpha * 255).toString(16).padStart(2, '0')}`]];
    }));
}

/** Lengths in points: px as is, rem at the browser's 16px. */
function points(prefix) {
    return sorted(Object.entries(themes.dark).filter(([token]) => token.startsWith(prefix)).flatMap(([token, raw]) => {
        const value = resolve(themes.dark, raw);
        const length = /^([\d.]+)(px|rem)$/.exec(value);
        if (length) return [[name(token).slice(prefix.length - 2), Number(length[1]) * (length[2] === 'rem' ? 16 : 1)]];
        const number = /^[\d.]+$/.exec(value);
        return number ? [[name(token).slice(prefix.length - 2), Number(value)]] : [];
    }));
}

/** Box shadows in both themes: each layer's offset, blur and spread in points, and its colour. */
function shadows(theme) {
    return sorted(Object.keys(themes[theme]).filter((token) => /^--shadow-(sm|md|lg|xl)$/.test(token)).map((token) => {
        const value = resolve(themes[theme], themes[theme][token]);
        const layers = value.split(/,(?![^(]*\))/).map((layer) => {
            const color = /(rgba?\([^)]*\)|#[0-9a-f]+)/i.exec(layer)?.[1] ?? 'rgba(0,0,0,0)';
            const [x = 0, y = 0, blur = 0, spread = 0] = layer.replace(color, '').trim().split(/\s+/).map((part) => parseFloat(part));
            const [r, g, b, alpha] = parseColor(color);
            return { x, y, blur, spread, color: `${toHex([r, g, b])}${Math.round(alpha * 255).toString(16).padStart(2, '0')}` };
        });
        return [name(token), layers];
    }));
}

const tokens = {
    source: 'client/src/design-tokens.css (npm run export:tokens)',
    colors: { dark: colors('dark'), light: colors('light') },
    spacing: points('--spacing-'),
    radius: points('--border-radius-'),
    fontSize: points('--font-size-'),
    lineHeight: points('--line-height-'),
    fontWeight: points('--font-weight-'),
    shadows: { dark: shadows('dark'), light: shadows('light') },
};
const text = `${JSON.stringify(tokens, null, 2)}\n`;

if (process.argv.includes('--check')) {
    const current = fs.existsSync(target) ? fs.readFileSync(target, 'utf8') : '';
    if (current !== text) {
        console.error('apple/FractalKit/Sources/FractalDesign/Tokens.json is stale: run ./run-tests.sh sync-generated');
        process.exit(1);
    }
    console.log('Design tokens for the iPhone app are current.');
} else {
    fs.writeFileSync(target, text);
    console.log(`Wrote ${path.relative(path.join(clientRoot, '..'), target)}`);
}
