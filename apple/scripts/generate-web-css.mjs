#!/usr/bin/env node
// Generates apple/FractalKit/Sources/FractalDesign/WebCSS.swift: the sizes FractalUI's screens take from the
// web's CSS modules, as they apply on a phone (planning/iphone-parity-phase-2-2026-11-30.md W3.2). A screen
// writes `WebCSS.ActivityBuilder.formGrid.gap` instead of copying `15` by hand; this script reads which
// rules the Swift asks for, resolves each in its module (the rule's own declarations, then any
// `@media (max-width: …)` that holds at phone width, the design tokens, rem at 16px) and writes only those.
// apple/web-css.json names each module's file. `--check` fails if the Swift is stale (tier 0).
//
//   node apple/scripts/generate-web-css.mjs [--check]
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const postcss = createRequire(path.join(root, 'client/package.json'))('postcss');
const SOURCES = path.join(root, 'apple/FractalKit/Sources/FractalUI');
const REGISTRY = path.join(root, 'apple/web-css.json');
const OUTPUT = path.join(root, 'apple/FractalKit/Sources/FractalDesign/WebCSS.swift');
const TOKENS = path.join(root, 'client/src/design-tokens.css');
// The narrowest phone the app is measured at (iPhone 12 / 16e) and the widest (iPhone 17 Pro).
const PHONE = { min: 390, max: 402 };

const problems = [];

/** The `WebCSS.Module.rule.property` references in FractalUI. */
function references() {
    const found = new Map();
    const walk = (dir) => fs.readdirSync(dir, { withFileTypes: true }).forEach((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return walk(full);
        if (!entry.name.endsWith('.swift')) return;
        for (const [, module, rule, property] of fs.readFileSync(full, 'utf8').matchAll(/WebCSS\.(\w+)\.(\w+)\.(\w+)/g)) {
            const rules = found.get(module) ?? new Map();
            // `WebCSS.Module.rule.self` names the rule (`let css = …self`); its properties are read through it.
            if (property === 'self') continue;
            rules.set(rule, new Set([...(rules.get(rule) ?? []), property]));
            found.set(module, rules);
        }
    });
    walk(SOURCES);
    // Properties read through a `let css = WebCSS.Module.rule.self` name: `css.gap` and the like.
    const walkAliases = (dir) => fs.readdirSync(dir, { withFileTypes: true }).forEach((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return walkAliases(full);
        if (!entry.name.endsWith('.swift')) return;
        const text = fs.readFileSync(full, 'utf8');
        for (const [, alias, module, rule] of text.matchAll(/let (\w+) = WebCSS\.(\w+)\.(\w+)\.self/g)) {
            const rules = found.get(module) ?? new Map();
            const wanted = new Set(rules.get(rule) ?? []);
            for (const [, property] of text.matchAll(new RegExp(`\\b${alias}\\.(\\w+)`, 'g'))) wanted.add(property);
            rules.set(rule, wanted);
            found.set(module, rules);
        }
    });
    walkAliases(SOURCES);
    return found;
}

/** The design tokens' values at :root. */
function tokens() {
    const values = {};
    postcss.parse(fs.readFileSync(TOKENS, 'utf8')).walkRules((rule) => {
        if (rule.selector.trim() !== ':root' || rule.parent.type !== 'root') return;
        rule.walkDecls(/^--/, (decl) => { values[decl.prop] = decl.value; });
    });
    return values;
}

/** Whether a media query holds on a phone, at every width the app is measured at. */
function holdsOnPhone(params) {
    return params.split(/\s+and\s+/).every((condition) => {
        const [, feature, value] = condition.match(/\(\s*([a-z-]+)\s*(?::\s*([^)]+))?\)/) ?? [];
        const px = parseFloat(value);
        if (feature === 'max-width') {
            if (px >= PHONE.min && px < PHONE.max) problems.push(`@media (max-width: ${value}) splits the phone widths`);
            return px >= PHONE.max;
        }
        if (feature === 'min-width') return px <= PHONE.min;
        if (feature === 'hover') return value?.trim() === 'none';
        if (feature === 'pointer') return value?.trim() === 'coarse';
        return false;
    });
}

/** Each declaration of `.rule` that applies on a phone, later ones winning. */
function declarations(file, rule) {
    const found = {};
    postcss.parse(fs.readFileSync(file, 'utf8')).walkRules((node) => {
        if (!node.selectors.some((selector) => selector.trim() === `.${rule}`)) return;
        for (let parent = node.parent; parent && parent.type !== 'root'; parent = parent.parent) {
            if (parent.type === 'atrule' && (parent.name !== 'media' || !holdsOnPhone(parent.params))) return;
        }
        node.walkDecls((decl) => { found[decl.prop] = decl.value; });
    });
    return found;
}

/** A CSS length (or number) as points: px, rem at 16px, tokens resolved. */
function points(value, values, where) {
    let text = value.trim();
    for (let depth = 0; depth < 8 && text.includes('var('); depth += 1) {
        text = text.replace(/var\(\s*(--[\w-]+)\s*(?:,\s*([^)]+))?\)/g, (_, name, fallback) => values[name] ?? fallback ?? `unresolved(${name})`);
    }
    const match = text.match(/^(-?[\d.]+)(px|rem)?$/);
    if (!match) {
        problems.push(`${where}: "${value}" isn't a plain length on a phone`);
        return 0;
    }
    return Number(match[1]) * (match[2] === 'rem' ? 16 : 1);
}

/** The sides of a shorthand: `padding: 8px 12px` → [8, 12, 8, 12]. */
function sides(value) {
    const parts = value.trim().split(/\s+(?![^(]*\))/);
    const [top, right = top, bottom = top, left = right] = parts;
    return [top, right, bottom, left];
}

/** Every property a rule offers, from its declarations. */
function properties(found) {
    const offered = {};
    for (const [prop, value] of Object.entries(found)) {
        const camel = prop.replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());
        if (prop === 'padding' || prop === 'margin') {
            const [top, right, bottom, left] = sides(value);
            Object.assign(offered, { [`${camel}Top`]: top, [`${camel}Right`]: right, [`${camel}Bottom`]: bottom, [`${camel}Left`]: left });
            if (new Set([top, right, bottom, left]).size === 1) offered[camel] = top;
            if (top === bottom) offered[`${camel}Vertical`] = top;
            if (right === left) offered[`${camel}Horizontal`] = right;
        } else if (/^border(-(top|right|bottom|left))?$/.test(prop)) {
            // A border shorthand's width (`1px solid var(--color-border)` → 1), as border(Top…)Width.
            const width = value.trim().split(/\s+(?![^(]*\))/).find((part) => /^(-?[\d.]+(px|rem)|var\(--[\w-]+\))$/.test(part));
            if (width) offered[`${camel}Width`] = width;
        } else if (prop === 'gap') {
            const [row, column = row] = value.trim().split(/\s+(?![^(]*\))/);
            Object.assign(offered, { rowGap: row, columnGap: column });
            if (row === column) offered.gap = row;
        } else {
            offered[camel] = value;
        }
    }
    return offered;
}

function generate() {
    const registry = JSON.parse(fs.readFileSync(REGISTRY, 'utf8')).modules;
    const values = tokens();
    const lines = [];
    for (const [module, rules] of [...references()].sort(([a], [b]) => a.localeCompare(b))) {
        const file = registry[module] && path.join(root, registry[module]);
        if (!file || !fs.existsSync(file)) {
            problems.push(`WebCSS.${module}: name its CSS module in apple/web-css.json`);
            continue;
        }
        lines.push(`    /// ${registry[module]}`, `    public enum ${module} {`);
        for (const [rule, wanted] of [...rules].sort(([a], [b]) => a.localeCompare(b))) {
            const offered = properties(declarations(file, rule));
            lines.push(`        public enum ${rule} {`);
            for (const property of [...wanted].sort()) {
                const where = `WebCSS.${module}.${rule}.${property}`;
                if (offered[property] === undefined) {
                    problems.push(`${where}: .${rule} sets no ${property} on a phone in ${registry[module]}`);
                    continue;
                }
                const value = points(offered[property], values, where);
                lines.push(`            public static let ${property}: CGFloat = ${Number(value.toFixed(3))}`);
            }
            lines.push('        }');
        }
        lines.push('    }');
    }
    return `// Generated by apple/scripts/generate-web-css.mjs from the web's CSS modules (apple/web-css.json). Don't edit.
import CoreGraphics

/// The web's CSS, as it applies on a phone, for the sizes FractalUI's screens take from it.
public enum WebCSS {
${lines.join('\n')}
}
`;
}

const swift = generate();
if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}
if (process.argv.includes('--check')) {
    const current = fs.existsSync(OUTPUT) ? fs.readFileSync(OUTPUT, 'utf8') : '';
    if (current !== swift) {
        console.error('✗ WebCSS.swift is stale: run node apple/scripts/generate-web-css.mjs');
        process.exit(1);
    }
    console.log('WebCSS.swift is current.');
} else {
    fs.writeFileSync(OUTPUT, swift);
    console.log(`Wrote ${path.relative(root, OUTPUT)}.`);
}
