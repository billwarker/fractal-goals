#!/usr/bin/env node
// Codemod & dry-run report (planning/iphone-parity-phase-2-2026-11-30.md W2.2):
// Reads spacing, font-size and border-radius tokens from client/src/design-tokens.css,
// finds literal px/rem values in CSS files under client/src, and maps every value within 1px
// of a token to `var(--token)`. Values with no token within 1px are reported as true one-offs,
// ranked by frequency.
//
//   node client/scripts/snap-to-tokens.mjs                         # dry run + markdown report
//   node client/scripts/snap-to-tokens.mjs --report <path>         # write report to custom path
//   node client/scripts/snap-to-tokens.mjs --write [--dir <subpath>]  # rewrite in place (NOT run by default)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { clientRoot, resolve as resolveToken, themes } from './lib/designTokens.mjs';

const root = path.resolve(clientRoot, '..');
const SOURCES = path.join(clientRoot, 'src');
const DEFAULT_REPORT = path.join(root, 'planning/web-style-snap-report-2026-12-01.md');
const ONE_OFF_COMMENT = /\/\*\s*one-off:\s*\S[\s\S]*?\*\//;
const IGNORED_PATH = /\/(__tests__|gallery)\//;

const args = process.argv.slice(2);
const option = (name, fallback = null) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
const writeMode = args.includes('--write');
const dirFilter = option('--dir', null);
const reportPath = path.resolve(root, option('--report', DEFAULT_REPORT));

/** Read a numeric px scale from design-tokens.css (`--spacing-*`, `--font-size-*`, `--border-radius-*`). */
function readScale(prefix) {
    return Object.entries(themes.dark)
        .filter(([token]) => token.startsWith(prefix))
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

/** Find the closest token in `scale` within `tolerance` px (inclusive). */
function snapToken(px, scale, tolerance = 1) {
    if (px === 0) return null; // 0 / 0px stays 0
    let best = null;
    for (const entry of scale) {
        const diff = Math.abs(px - entry.px);
        if (diff <= tolerance && (!best || diff < best.diff || (diff === best.diff && entry.px < best.entry.px))) {
            best = { entry, diff };
        }
    }
    return best;
}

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

function dirKey(relFile) {
    const rel = relFile.replace(/^client\/src\//, '');
    const parts = rel.split('/');
    if (parts.length === 1) return 'src (root)';
    if (parts[0] === 'components' && parts.length >= 3) return `components/${parts[1]}`;
    return parts[0];
}

/**
 * Replace literal px/rem lengths in a CSS declaration value outside var(...) and calc(...).
 * Returns `{ nextValue, hits }` where each hit is `{ raw, px, snap }`.
 */
function processValue(value, category) {
    const scale = SCALES[category];
    const hits = [];
    // Split on var(...), calc(...), clamp(...), min(...), max(...) so we don't corrupt nested expressions.
    const TOKEN_RE = /(?:\b(?:var|calc|clamp|min|max)\([^()]*\))|((?<![a-zA-Z0-9_.-])-?(?:\d*\.\d+|\d+)(px|rem)\b)/g;
    const nextValue = value.replace(TOKEN_RE, (whole, literal, unit) => {
        if (!literal) return whole; // inside var/calc/etc.
        const num = parseFloat(literal);
        if (num <= 0) return whole; // 0px or negative margins are not scale tokens
        const px = Math.round(num * (unit === 'rem' ? 16 : 1) * 100) / 100;
        // Pill radii (999px / 9999px) are intentional full-pill values, not radius scale misses.
        if (category === 'radius' && px >= 999) return whole;
        const snap = snapToken(px, scale, 1);
        hits.push({ raw: literal, px, snap });
        return snap ? `var(${snap.entry.token})` : whole;
    });
    return { nextValue, hits };
}

const byDir = new Map();
const oneOffs = new Map();
const snapCounts = new Map();
let totalLiterals = 0;
let totalExact = 0;
let totalWithin1 = 0;
let totalOneOff = 0;
let filesChanged = 0;

for (const file of walkCss(SOURCES).sort()) {
    const rel = path.relative(root, file);
    if (rel === 'client/src/design-tokens.css') continue;
    if (IGNORED_PATH.test(`/${rel}`)) continue;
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

        const { nextValue, hits } = processValue(value, category);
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

const lines = [
    '# Web Style Snap-to-Tokens Report (Dry Run)',
    '',
    'Generated by `node client/scripts/snap-to-tokens.mjs` from `client/src/design-tokens.css`.',
    'No CSS files were modified (`--write` was not run).',
    '',
    '## Token scales',
    '',
    `- **Font sizes:** ${formatScale(SCALES.fontSize)}`,
    `- **Spacing (\`padding\`, \`margin\`, \`gap\`):** ${formatScale(SCALES.spacing)}`,
    `- **Radii (\`border-radius\`):** ${formatScale(SCALES.radius)}`,
    '',
    '## Summary',
    '',
    `- **Total literal length occurrences scanned:** ${totalLiterals}`,
    `- **Snappable within 1px:** ${totalSnap} (${snapPct}%) — **${totalExact}** exact matches, **${totalWithin1}** within ±1px`,
    `- **True one-offs (>1px from any token):** ${totalOneOff} across ${sortedOneOffs.length} distinct (category, px) values`,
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
    'Values with no token within 1px — candidates to either add to `design-tokens.css`, snap to a nearby token deliberately, or mark with `/* one-off: reason */`.',
    '',
    '| Rank | Category | Value (px) | Raw forms | Occurrences | Files | Example files |',
    '|---:|---|---:|---|---:|---:|---|',
    ...sortedOneOffs.map((entry, idx) => {
        const examples = [...entry.files].slice(0, 3).map((f) => `\`${f.replace(/^client\/src\//, '')}\``).join(', ');
        return `| ${idx + 1} | ${entry.category} | ${entry.px}px | ${[...entry.rawForms].sort().map((r) => `\`${r}\``).join(', ')} | ${entry.count} | ${entry.files.size} | ${examples} |`;
    }),
    '',
];

if (!writeMode) {
    fs.mkdirSync(path.dirname(reportPath), { recursive: true });
    fs.writeFileSync(reportPath, lines.join('\n'));
    console.log(`Wrote ${path.relative(root, reportPath)}`);
    console.log(`Dry run: ${totalLiterals} literals (${totalSnap} snappable [${snapPct}%]: ${totalExact} exact, ${totalWithin1} ±1px; ${totalOneOff} true one-offs across ${sortedOneOffs.length} values).`);
    console.log('Top 10 true one-offs:');
    for (const entry of sortedOneOffs.slice(0, 10)) {
        console.log(`  ${String(entry.count).padStart(4)}×  ${entry.category.padEnd(8)} ${String(`${entry.px}px`).padEnd(7)} (${[...entry.rawForms].sort().join(', ')}) in ${entry.files.size} files`);
    }
} else {
    console.log(`Wrote ${filesChanged} CSS files (${totalSnap} literals snapped; ${totalOneOff} true one-offs left untouched).`);
}
