#!/usr/bin/env node
// The reuse ratchet (planning/iphone-real-device-performance-and-shared-components-2026-12-01.md,
// "Consolidation"): counts the places FractalUI's screens build by hand what a shared component already does
// — text styled by hand instead of FGText/FGHeading, buttons styled `.plain` instead of the FGButton styles,
// system menus instead of the web's dropdown (FGDropdown), system spinners instead of FGLoadingState / FGSpinner,
// hand-drawn close glyphs instead of the CloseButton, system confirmation dialogs instead of the web's modals —
// per file, and fails when any file's count rises above apple/reuse-budget.json. Budgets only fall: `--update`
// lowers them to today's counts. Primitives and the gallery are where these belong, so they aren't counted.
// A fix to a screen uses the shared component, or adds the variant it lacks to it.
//
//   node apple/scripts/check-native-reuse.mjs [--update] [--top 15]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const SOURCES = path.join(root, 'apple/FractalKit/Sources/FractalUI');
const BUDGET = path.join(root, 'apple/reuse-budget.json');
const EXEMPT = /\/(Primitives|Gallery)\//;
const args = process.argv.slice(2);

/** What counts as built by hand, and the shared component that replaces it. */
const PATTERNS = {
    handText: /\.font\((?:Metric\.font\(|\.system\()/g, // FGText / FGHeading
    plainButton: /\.buttonStyle\(\.plain\)/g, // FGButtonStyle / FGIconButtonStyle
    systemMenu: /(?<![A-Za-z])Menu\s*\{/g, // .fgDropdown + FGDropdownMenu
    spinner: /ProgressView\(/g, // FGLoadingState / FGSpinner
    closeGlyph: /CloseGlyph\(\)|CloseMark\(\)/g, // the CloseButton (FGIconButtonStyle + WebIcons.close)
    systemDialog: /\.confirmationDialog\(/g, // the web's confirm modals (.fgModal)
};

function files(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return files(full);
        return entry.name.endsWith('.swift') ? [full] : [];
    });
}

const counts = {};
const totals = Object.fromEntries(Object.keys(PATTERNS).map((kind) => [kind, 0]));
for (const file of files(SOURCES)) {
    const relative = path.relative(root, file);
    if (EXEMPT.test(`/${relative}`)) continue;
    const source = fs.readFileSync(file, 'utf8');
    const byKind = Object.fromEntries(Object.entries(PATTERNS).map(([kind, pattern]) => [kind, (source.match(pattern) || []).length]));
    const total = Object.values(byKind).reduce((sum, count) => sum + count, 0);
    for (const [kind, count] of Object.entries(byKind)) totals[kind] += count;
    if (total) counts[relative] = { total, ...byKind };
}

// A shared style asked for a variant and size the web never measured: FGButtonStyle would fall back (and a Debug
// build stop), as an add-activity modal asking for `button.chip.xs` once crashed the app. Every `.fg(…)` and
// `.fgIcon(…)` must name a measured specimen (apple/FractalKit/Sources/FractalDesign/ComponentSpecs.swift).
const specIds = new Set(fs.readFileSync(path.join(root, 'apple/FractalKit/Sources/FractalDesign/ComponentSpecs.swift'), 'utf8')
    .match(/"(?:button|iconButton)\.[a-zA-Z]+\.[a-z]+"/g)?.map((id) => id.slice(1, -1)) ?? []);
const unmeasured = [];
for (const file of files(SOURCES)) {
    const source = fs.readFileSync(file, 'utf8');
    for (const match of source.matchAll(/\.(fg|fgIcon)\((?:\.(\w+))?(?:,\s*size:\s*\.(\w+))?/g)) {
        const [whole, style, variant, size] = match;
        if (whole.endsWith('(') && !variant && !size && source[match.index + whole.length] !== ')') continue;
        const id = style === 'fg'
            ? `button.${variant ?? 'primary'}.${size ?? 'md'}`
            : `iconButton.${variant ?? 'ghost'}.${size ?? 'md'}`;
        if (!specIds.has(id)) {
            unmeasured.push(`${path.relative(root, file)}:${source.slice(0, match.index).split('\n').length}: ${id} isn't a measured specimen.`);
        }
    }
}
if (unmeasured.length) {
    console.error(unmeasured.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
}

const budget = fs.existsSync(BUDGET) ? JSON.parse(fs.readFileSync(BUDGET, 'utf8')).files : {};
const total = Object.values(counts).reduce((sum, entry) => sum + entry.total, 0);
const problems = Object.entries(counts)
    .filter(([file, entry]) => entry.total > (budget[file] ?? 0))
    .map(([file, entry]) => {
        const kinds = Object.keys(PATTERNS).filter((kind) => entry[kind]).map((kind) => `${kind} ${entry[kind]}`).join(', ');
        return `${file}: ${entry.total} built by hand (budget ${budget[file] ?? 0}: ${kinds}). Use the shared component, or add the variant it lacks.`;
    });

if (args.includes('--update')) {
    const files = Object.fromEntries(Object.keys(counts).sort().map((file) => [file, Math.min(counts[file].total, budget[file] ?? Infinity)]));
    fs.writeFileSync(BUDGET, `${JSON.stringify({
        about: 'Places FractalUI builds by hand what a shared component does, per file (apple/scripts/check-native-reuse.mjs). Budgets only fall.',
        total: Object.values(files).reduce((sum, count) => sum + count, 0),
        byKind: totals,
        files,
    }, null, 2)}\n`);
    console.log(`Wrote ${path.relative(root, BUDGET)}: ${total} across ${Object.keys(counts).length} files.`);
} else if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
} else {
    const allowed = Object.values(budget).reduce((sum, count) => sum + count, 0);
    console.log(`Native reuse: ${total} built by hand (budget ${allowed})${total < allowed ? ': run with --update to lower the budget' : ''}.`);
    const top = Number(args[args.indexOf('--top') + 1]) || 0;
    if (top) {
        Object.entries(counts).sort((a, b) => b[1].total - a[1].total).slice(0, top)
            .forEach(([file, entry]) => console.log(`  ${String(entry.total).padStart(4)} ${file}`));
    }
}
