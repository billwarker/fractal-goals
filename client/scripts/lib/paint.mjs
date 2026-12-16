// Comparing what the web and the iPhone draw (planning/iphone-state-parity-2026-12-08.md §3): whole pictures by
// pixels (component-diff.mjs's gallery, surface-diff.mjs's surfaces), and each part of a surface by its paint,
// the colour it's filled with and the colour of what's drawn on it (its text or icon). A part can sit exactly
// where the web's does and still be wrong: a label drawn in the background's colour, a selection without its
// highlight, a hint in the wrong colour. Geometry can't see those; paint can.
import fs from 'node:fs';
import path from 'node:path';

import pixelmatch from 'pixelmatch';
import { PNG } from 'pngjs';

export const readPng = (file) => PNG.sync.read(fs.readFileSync(file));

/**
 * Both images on one canvas the larger of the two, top-left aligned; what only one covers counts as different.
 * Writes web | iPhone | difference to `diffFile` for the report, and returns the share of pixels the same.
 */
export function pixelScore(webFile, nativeFile, diffFile) {
    const web = readPng(webFile);
    const native = readPng(nativeFile);
    const width = Math.max(web.width, native.width);
    const height = Math.max(web.height, native.height);
    const place = (image) => {
        const canvas = new PNG({ width, height });
        canvas.data.fill(0);
        PNG.bitblt(image, canvas, 0, 0, image.width, image.height, 0, 0);
        return canvas;
    };
    const [a, b] = [place(web), place(native)];
    const diff = new PNG({ width, height });
    const different = pixelmatch(a.data, b.data, diff.data, width, height, { threshold: 0.15, includeAA: false, alpha: 0.2 });
    const strip = new PNG({ width: width * 3 + 24, height });
    strip.data.fill(255);
    PNG.bitblt(a, strip, 0, 0, width, height, 0, 0);
    PNG.bitblt(b, strip, 0, 0, width, height, width + 12, 0);
    PNG.bitblt(diff, strip, 0, 0, width, height, width * 2 + 24, 0);
    fs.mkdirSync(path.dirname(diffFile), { recursive: true });
    fs.writeFileSync(diffFile, PNG.sync.write(strip));
    return 1 - different / (width * height);
}

/** sRGB (0–255) to CIE Lab (D65). */
export function lab([r, g, b]) {
    const linear = (channel) => {
        const c = channel / 255;
        return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
    };
    const [lr, lg, lb] = [linear(r), linear(g), linear(b)];
    const x = (lr * 0.4124 + lg * 0.3576 + lb * 0.1805) / 0.95047;
    const y = lr * 0.2126 + lg * 0.7152 + lb * 0.0722;
    const z = (lr * 0.0193 + lg * 0.1192 + lb * 0.9505) / 1.08883;
    const f = (t) => (t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116);
    return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
}

/** How different two colours look (CIE76): about 2 is just noticeable, 10 plainly different. */
export const deltaE = (a, b) => Math.hypot(...lab(a).map((value, index) => value - lab(b)[index]));

const hex = (rgb) => `#${rgb.map((channel) => Math.round(channel).toString(16).padStart(2, '0')).join('')}`;

/**
 * A part's paint in `image` (a surface's capture, `scale` pixels to the point), from its box in points:
 * `fill`, the colour most of it is (quantised, so antialiasing doesn't split it), and `ink`, what's drawn on
 * it (the average of the pixels furthest from the fill), with `contrast` between them. Null when the box is
 * outside the picture (a part scrolled out of the capture).
 */
export function paintOf(image, { x, y, width, height }, scale) {
    const [left, top] = [Math.round(x * scale), Math.round(y * scale)];
    const [right, bottom] = [Math.round((x + width) * scale), Math.round((y + height) * scale)];
    if (left < 0 || top < 0 || right > image.width || bottom > image.height || right - left < 2 || bottom - top < 2) return null;
    const pixels = [];
    const counts = new Map();
    for (let row = top; row < bottom; row += 1) {
        for (let column = left; column < right; column += 1) {
            const offset = (row * image.width + column) * 4;
            if (image.data[offset + 3] < 128) continue;
            const rgb = [image.data[offset], image.data[offset + 1], image.data[offset + 2]];
            pixels.push(rgb);
            const key = rgb.map((channel) => channel >> 3).join(',');
            counts.set(key, (counts.get(key) || 0) + 1);
        }
    }
    if (!pixels.length) return null;
    const [mode] = [...counts.entries()].reduce((best, entry) => (entry[1] > best[1] ? entry : best));
    const fill = mode.split(',').map((channel) => (Number(channel) << 3) + 4);
    const fillLab = lab(fill);
    const distance = (rgb) => Math.hypot(...lab(rgb).map((value, index) => value - fillLab[index]));
    const far = pixels.map((rgb) => [distance(rgb), rgb]).filter(([d]) => d > 8).sort((a, b) => b[0] - a[0]);
    // The furthest tenth: a glyph's core, not its antialiased edge.
    const core = far.slice(0, Math.max(1, Math.ceil(far.length * 0.1)));
    const ink = far.length >= 4
        ? [0, 1, 2].map((channel) => core.reduce((sum, [, rgb]) => sum + rgb[channel], 0) / core.length)
        : fill;
    return { fill: hex(fill), ink: hex(ink), contrast: Math.round(deltaE(fill, ink)), rgb: { fill, ink } };
}

// What counts as a paint difference. Lenient: Chrome and UIKit antialias and blend differently.
const FILL_LIMIT = 12;
const INK_LIMIT = 20;
// Ink this faint against its fill doesn't read: a label in the background's colour.
const VISIBLE = 15;

/** How a part's paint on the iPhone differs from the web's, in words, or null when it matches. */
export function paintDifference(web, native) {
    if (!web || !native) return null;
    const issues = [];
    const fill = deltaE(web.rgb.fill, native.rgb.fill);
    if (fill > FILL_LIMIT) issues.push(`fill ${web.fill} → ${native.fill}`);
    if (web.contrast >= 2 * VISIBLE && native.contrast < VISIBLE) issues.push(`nothing visible on it (web's ink ${web.ink})`);
    else if (native.contrast >= 2 * VISIBLE && web.contrast < VISIBLE) issues.push(`ink ${native.ink} the web doesn't draw`);
    else if (web.contrast >= VISIBLE && native.contrast >= VISIBLE && deltaE(web.rgb.ink, native.rgb.ink) > INK_LIMIT) {
        issues.push(`ink ${web.ink} → ${native.ink}`);
    }
    return issues.length ? issues.join(', ') : null;
}
