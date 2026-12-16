// Reads src/design-tokens.css: both themes (light inherits whatever its block doesn't override),
// var() chains resolved, colours parsed. Shared by the contrast gate and the iPhone app's export,
// so the colours the app ships are the colours the gate checked.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const clientRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const source = fs.readFileSync(path.join(clientRoot, 'src/design-tokens.css'), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');

function block(selector) {
    const start = source.indexOf(`${selector} {`);
    if (start === -1) throw new Error(`design-tokens.css has no ${selector} block`);
    const body = source.slice(source.indexOf('{', start) + 1, source.indexOf('\n}', start));
    const tokens = {};
    for (const match of body.matchAll(/(--[\w-]+)\s*:\s*([^;]+);/g)) tokens[match[1]] = match[2].trim();
    return tokens;
}

const darkTokens = block(':root');
export const themes = { dark: darkTokens, light: { ...darkTokens, ...block('[data-theme="light"]') } };

export function resolve(tokens, value, depth = 0) {
    if (depth > 12) throw new Error(`var() cycle while resolving ${value}`);
    return value.replace(/var\((--[\w-]+)(?:\s*,\s*([^)]+))?\)/g, (_, name, fallback) => {
        const next = tokens[name] ?? fallback;
        if (next === undefined) throw new Error(`undefined token ${name}`);
        return resolve(tokens, next, depth + 1);
    });
}

export const toHex = (channels) => `#${channels.map((channel) => Math.round(channel).toString(16).padStart(2, '0')).join('')}`;

/**
 * A resolved colour as [r, g, b, alpha] (0–255, alpha 0–1), or null for anything else.
 * `color-mix(in srgb, …)` mixes premultiplied, as browsers do, so a mix with `transparent` keeps the
 * colour and scales its alpha.
 */
export function parseColor(value) {
    const hex = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(value);
    if (hex) {
        const digits = hex[1].length === 3 ? hex[1].replace(/./g, '$&$&') : hex[1];
        return [0, 2, 4].map((offset) => parseInt(digits.slice(offset, offset + 2), 16)).concat(1);
    }
    const rgb = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$/i.exec(value);
    if (rgb) return [Number(rgb[1]), Number(rgb[2]), Number(rgb[3]), rgb[4] === undefined ? 1 : Number(rgb[4])];
    const mix = /^color-mix\(in srgb,\s*(.+?)\s+([\d.]+)%\s*,\s*(.+?)\s*\)$/i.exec(value);
    if (mix) {
        const [first, second] = [parseColor(mix[1]), parseColor(mix[3])];
        if (!first || !second) return null;
        const weight = Number(mix[2]) / 100;
        const alpha = first[3] * weight + second[3] * (1 - weight);
        if (alpha === 0) return [0, 0, 0, 0];
        return first.slice(0, 3)
            .map((channel, index) => (channel * first[3] * weight + second[index] * second[3] * (1 - weight)) / alpha)
            .concat(alpha);
    }
    if (value === 'white') return [255, 255, 255, 1];
    if (value === 'black') return [0, 0, 0, 1];
    if (value === 'transparent') return [0, 0, 0, 0];
    return null;
}
