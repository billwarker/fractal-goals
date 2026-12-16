#!/usr/bin/env node
// Codemod & dry-run report (planning/iphone-parity-phase-2-2026-11-30.md W2.2):
// Reads spacing, font-size and border-radius tokens from client/src/design-tokens.css,
// verifies every candidate token has a single constant value across all stylesheets,
// finds literal px/rem values in CSS files under client/src, and maps every value within
// tolerance (0px with --exact-only, 1px by default) to `var(--token)`.
//
//   node client/scripts/snap-to-tokens.mjs                              # dry run + markdown report
//   node client/scripts/snap-to-tokens.mjs --exact-only --write         # rewrite exact matches only
//   node client/scripts/snap-to-tokens.mjs --report <path>              # write report to custom path
//   node client/scripts/snap-to-tokens.mjs --write [--dir <subpath>]    # rewrite in place
import fs from 'node:fs';
import path from 'node:path';

import { clientRoot, resolve as resolveToken, themes } from './lib/designTokens.mjs';

const root = path.resolve(clientRoot, '..');
const SOURCES = path.join(clientRoot, 'src');
const DEFAULT_REPORT = path.join(root, 'planning/web-style-snap-report-2026-12-01.md');
const ONE_OFF_COMMENT = /\/\*\s*one-off:\s*\S[\s\S]*?\*\//;
const IGNORED_PATH = /\/(__tests__|gallery)\//;
const NON_APP_PATH = /\/(admin|landing|demo|logs)\/|\/pages\/(Admin|Landing|Logs)\./i;

const args = process.argv.slice(2);
const option = (name, fallback = null) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const writeMode = args.includes('--write');
const exactOnly = args.includes('--exact-only');
const tolerance = exactOnly ? 0 : 1;
const dirFilter = option('--dir', null);
const reportPath = path.resolve(root, option('--report', DEFAULT_REPORT));

function walkCss(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) {
            if (entry.name === '__tests__' || entry.name === 'node_modules') return [];
            return walkCss(full);
        }
        return entry.name.endsWith('.css') ? [full] : [];
    });
}

/**
 * Scan every CSS file under client/src for definitions of --spacing-*, --font-size-*, --border-radius-*.
 * Any token defined more than once (e.g. overridden in a media query, [data-theme], or container rule)
 * is excluded from snapping so exact replacement is guaranteed to render identically.
 */
function findVaryingTokens(allCssFiles) {
    const defs = new Map();
    const DEF_RE = /^\s*(--(?:spacing|font-size|border-radius)-[\w-]+)\s*:\s*([^;]+)/;
    for (const file of allCssFiles) {
        const rel = path.relative(root, file);
        const lines = fs.readFileSync(file, 'utf8').split('\n');
        for (const rawLine of lines) {
            const line = rawLine.replace(/\/\*[\s\S]*?\*\//g, '');
            const m = DEF_RE.exec(line);
            if (!m) continue;
            const [, token, rawVal] = m;
            const val = rawVal.trim();
            const list = defs.get(token) ?? [];
            list.push({ file: rel, val });
            defs.set(token, list);
        }
    }
    const excluded = new Map();
    for (const [token, list] of defs.entries()) {
        const distinct = new Set(list.map((d) => d.val));
        if (distinct.size > 1 || list.length > 1) {
            excluded.set(token, list);
        }
    }
    return excluded;
}

const allCssFiles = walkCss(SOURCES).sort();
const varyingTokens = findVaryingTokens(allCssFiles);

/** Read a numeric px scale from design-tokens.css, excluding any token that varies across stylesheets. */
function readScale(prefix) {
    return Object.entries(themes.dark)
        .filter(([token]) => token.startsWith(prefix) && !varyingTokens.has(token))
        .flatMap(([token, raw]) => {
            const value = resolveToken(themes.dark, raw);
            const match = /^([\d.]+)(px|rem)$/.exec(value);
            if (!match) return [];
            const px = Number(match[1]) * (match[2] === 'rem' ? 16 : 1);
            return [{ token, raw: value, px }];
        })
        .sort((a, b) => a.px - b.px);
}

const SCALES = {
    fontSize: readScale('--font-size-'),
    spacing: readScale('--spacing-'),
    radius: readScale('--border-radius-'),
};

const PROP_CATEGORY = [
    [/^font-size$/, 'fontSize'],
    [/^padding(?:-(?:top|right|bottom|left|inline|inline-start|inline-end|block|block-start|block-end))?$/, 'spacing'],
    [/^margin(?:-(?:top|right|bottom|left|inline|inline-start|inline-end|block|block-start|block-end))?$/, 'spacing'],
    [/^(?:(?:row|column)-)?gap$/, 'spacing'],
    [/^border-(?:(?:top|bottom)-(?:left|right)-)?radius$/, 'radius'],
];

function categoryFor(prop) {
    for (const [re, category] of PROP_CATEGORY) if (re.test(prop)) return category;
    return null;
}

function snapToken(px, scale, tol) {
    if (px === 0) return null;
    let best = null;
    for (const entry of scale) {
        const diff = Math.abs(px - entry.px);
        if (diff <= tol && (!best || diff < best.diff || (diff === best.diff && entry.px < best.entry.px))) {
            best = { entry, diff };
        }
    }
    return best;
}

function dirKey(relFile) {
    const rel = relFile.replace(/^client\/src\//, '');
    const parts = rel.split('/');
    if (parts.length === 1) return 'src (root)';
    if (parts[0] === 'components' && parts.length >= 3) return `components/${parts[1]}`;
    return parts[0];
}

/**
 * Split a CSS value into segments, isolating balanced function calls like calc(...), var(...),
 * clamp(...), min(...), max(...) (including nested parens) so we never rewrite literals inside them.
 */
function processValue(value, category, tol) {
    // Skip elliptical border-radius shorthand (`a / b`) where token replacement could be ambiguous.
    if (category === 'radius' && value.includes('/')) {
        return { nextValue: value, hits: [] };
    }
    const scale = SCALES[category];
    const hits = [];
    const FN_SKIP = /\b(?:var|calc|clamp|min|max)\s*\(/gi;
    const ranges = [];
    let match;
    while ((match = FN_SKIP.exec(value)) !== null) {
        const start = match.index;
        let depth = 1;
        let i = FN_SKIP.lastIndex;
        while (i < value.length && depth > 0) {
            if (value[i] === '(') depth += 1;
            else if (value[i] === ')') depth -= 1;
            i += 1;
        }
        ranges.push([start, i]);
        FN_SKIP.lastIndex = i;
    }

    const LITERAL_RE = /(?<![a-zA-Z0-9_.-])(-?(?:\d*\.\d+|\d+))(px|rem)\b/g;
    let out = '';
    let cursor = 0;

    const rewriteSegment = (segment) => segment.replace(LITERAL_RE, (whole, numStr, unit) => {
        const num = parseFloat(numStr);
        if (num <= 0) return whole; // 0px or negative margins stay untouched
        const px = Math.round(num * (unit === 'rem' ? 16 : 1) * 100) / 100;
        if (category === 'radius' && px >= 999) return whole;
        const snap = snapToken(px, scale, tol);
        hits.push({ raw: whole, px, snap });
        return snap ? `var(${snap.entry.token})` : whole;
    });

    for (const [start, end] of ranges) {
        out += rewriteSegment(value.slice(cursor, start));
        out += value.slice(start, end);
        cursor = end;
    }
    out += rewriteSegment(value.slice(cursor));
    return { nextValue: out, hits };
}

const byDir = new Map();
const oneOffs = new Map();
const snapCounts = new Map();
const skippedNonAppFiles = [];
let totalLiterals = 0;
let totalExact = 0;
let totalWithin1 = 0;
let totalOneOff = 0;
let filesChanged = 0;

for (const file of allCssFiles) {
    const rel = path.relative(root, file);
    if (rel === 'client/src/design-tokens.css' || rel === 'client/src/index.css') continue;
    if (IGNORED_PATH.test(`/${rel}`)) continue;
    if (exactOnly && NON_APP_PATH.test(`/${rel}`)) {
        skippedNonAppFiles.push(rel);
        continue;
    }
    if (dirFilter && !rel.includes(dirFilter)) continue;

    const dir = dirKey(rel);
    const source = fs.readFileSync(file, 'utf8');
    const lines = source.split('\n');
    let fileModified = false;
    let inBlockComment = false;

    const nextLines = lines.map((rawLine) => {
        if (ONE_OFF_COMMENT.test(rawLine)) return rawLine;
        if (inBlockComment) {
            if (rawLine.includes('*/')) inBlockComment = false;
            return rawLine;
        }
        if (rawLine.includes('/*') && !rawLine.includes('*/')) {
            inBlockComment = true;
            return rawLine;
        }
        const declMatch = /^(\s*)([\w-]+)(\s*:\s*)([^;]+)(;.*)$/.exec(rawLine);
        if (!declMatch) return rawLine;
        const [, indent, prop, sep, value, rest] = declMatch;
        const category = categoryFor(prop);
        if (!category) return rawLine;

        const { nextValue, hits } = processValue(value, category, tolerance);
        if (!hits.length) return rawLine;

        const stats = byDir.get(dir) ?? { files: new Set(), total: 0, exact: 0, within1: 0, oneOff: 0 };
        stats.files.add(rel);
        byDir.set(dir, stats);

        for (const hit of hits) {
            totalLiterals += 1;
            stats.total += 1;
            if (hit.snap) {
                if (hit.snap.diff === 0) {
                    totalExact += 1;
                    stats.exact += 1;
                } else {
                    totalWithin1 += 1;
                    stats.within1 += 1;
                }
                const sk = `${category} → ${hit.snap.entry.token} (${hit.snap.entry.px}px)`;
                snapCounts.set(sk, (snapCounts.get(sk) || 0) + 1);
            } else {
                totalOneOff += 1;
                stats.oneOff += 1;
                const key = `${category}|${hit.px}px`;
                const entry = oneOffs.get(key) ?? { category, px: hit.px, rawForms: new Set(), count: 0, files: new Set() };
                entry.rawForms.add(hit.raw);
                entry.count += 1;
                entry.files.add(rel);
                oneOffs.set(key, entry);
            }
        }

        if (nextValue !== value) {
            fileModified = true;
            return `${indent}${prop}${sep}${nextValue}${rest}`;
        }
        return rawLine;
    });

    if (writeMode && fileModified) {
        fs.writeFileSync(file, nextLines.join('\n'));
        filesChanged += 1;
    }
}

const totalSnap = totalExact + totalWithin1;
const snapPct = totalLiterals ? ((totalSnap / totalLiterals) * 100).toFixed(1) : '0.0';
const sortedDirs = [...byDir.entries()].sort((a, b) => b[1].total - a[1].total);
const sortedOneOffs = [...oneOffs.values()].sort((a, b) => b.count - a.count || a.px - b.px);
const sortedSnaps = [...snapCounts.entries()].sort((a, b) => b[1] - a[1]);

const formatScale = (scale) => scale.map((s) => `\`${s.token}\` (${s.px}px)`).join(', ');

if (!writeMode) {
    const lines = [
        '# Web Style Snap-to-Tokens Report (Dry Run)',
        '',
        `Generated by \`node client/scripts/snap-to-tokens.mjs${exactOnly ? ' --exact-only' : ''}\` from \`client/src/design-tokens.css\`.`,
        'No CSS files were modified (`--write` was not run).',
        '',
        '## Token scales & override check',
        '',
        `- **Font sizes:** ${formatScale(SCALES.fontSize)}`,
        `- **Spacing (\`padding\`, \`margin\`, \`gap\`):** ${formatScale(SCALES.spacing)}`,
        `- **Radii (\`border-radius\`):** ${formatScale(SCALES.radius)}`,
        `- **Excluded varying tokens:** ${varyingTokens.size ? [...varyingTokens.keys()].map((t) => `\`${t}\``).join(', ') : 'None (all 21 numeric tokens have a single constant definition across `client/src/`)'}`,
        `- **Excluded files:** \`client/src/design-tokens.css\`, \`client/src/index.css\` (defines root \`font-size: 16px\`), \`__tests__/\`, \`gallery/\`${exactOnly ? `, plus ${skippedNonAppFiles.length} admin/landing/demo/logs CSS files` : ''}`,
        '',
        '## Summary',
        '',
        `- **Total literal length occurrences scanned:** ${totalLiterals}`,
        `- **Snappable (tolerance ${tolerance}px):** ${totalSnap} (${snapPct}%) — **${totalExact}** exact matches, **${totalWithin1}** within ±1px`,
        `- **Non-snappable / one-offs:** ${totalOneOff} across ${sortedOneOffs.length} distinct (category, px) values`,
        '',
        '## Per-directory breakdown',
        '',
        '| Directory | CSS files | Literals | Exact | ±1px | Snappable % | One-offs |',
        '|---|---:|---:|---:|---:|---:|---:|',
        ...sortedDirs.map(([dir, s]) => {
            const pct = s.total ? (((s.exact + s.within1) / s.total) * 100).toFixed(0) : '0';
            return `| \`${dir}\` | ${s.files.size} | ${s.total} | ${s.exact} | ${s.within1} | ${pct}% | ${s.oneOff} |`;
        }),
        '',
        '## Most common token snaps',
        '',
        '| Target token | Count |',
        '|---|---:|',
        ...sortedSnaps.map(([label, count]) => `| ${label} | ${count} |`),
        '',
        '## True one-offs (ranked by frequency)',
        '',
        'Values with no token within tolerance — candidates to either add to `design-tokens.css`, snap to a nearby token deliberately, or mark with `/* one-off: reason */`.',
        '',
        '| Rank | Category | Value (px) | Raw forms | Occurrences | Files | Example files |',
        '|---:|---|---:|---|---:|---:|---|',
        ...sortedOneOffs.map((entry, idx) => {
            const examples = [...entry.files].slice(0, 3).map((f) => `\`${f.replace(/^client\/src\//, '')}\``).join(', ');
            return `| ${idx + 1} | ${entry.category} | ${entry.px}px | ${[...entry.rawForms].sort().map((r) => `\`${r}\``).join(', ')} | ${entry.count} | ${entry.files.size} | ${examples} |`;
        }),
        '',
    ];
    fs.mkdirSync(path.dirname(reportPath), { recursive: true });
    fs.writeFileSync(reportPath, lines.join('\n'));
    console.log(`Wrote ${path.relative(root, reportPath)}`);
    console.log(`Dry run (${exactOnly ? 'exact-only' : '±1px'}): ${totalLiterals} literals (${totalSnap} snappable [${snapPct}%]: ${totalExact} exact, ${totalWithin1} ±1px; ${totalOneOff} one-offs).`);
} else {
    console.log(`Wrote ${filesChanged} CSS files (${exactOnly ? 'exact-only' : '±1px'}: ${totalSnap} literals snapped; ${totalOneOff} left untouched; ${varyingTokens.size} varying tokens excluded; ${skippedNonAppFiles.length} admin/landing/demo/logs files skipped).`);
}
