#!/usr/bin/env node
// The native literal ratchet (planning/iphone-component-parity-system-2026-11-30.md step E): counts the sizes
// and colours FractalUI's screens set by hand instead of taking them from the web (ComponentSpecs, the design
// tokens, the primitives), per file, and fails when any file's count rises above apple/literal-budget.json.
// Budgets only fall: `--update` lowers them to today's counts (a file that got worse keeps its budget).
// Primitives, the gallery and generated files are the place sizes belong, so they aren't counted.
// A size moved into a named constant (`static let gap: CGFloat = 15`) still counts, unless its line cites the
// web rule it copies (`// web: client/src/…/X.module.css .selector`) and that file exists.
//
//   node apple/scripts/check-native-literals.mjs [--update] [--top 15]
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const SOURCES = path.join(root, 'apple/FractalKit/Sources/FractalUI');
const BUDGET = path.join(root, 'apple/literal-budget.json');
const EXEMPT = /\/(Primitives|Gallery)\//;
const args = process.argv.slice(2);

/** What counts as a hand-set value. */
const PATTERNS = {
    fontSize: /Metric\.font\(size:\s*\d[\d.]*|\.font\(\.system\(size:\s*\d[\d.]*/g,
    padding: /\.padding\((?:\.[a-zA-Z]+,\s*)?-?\d[\d.]*\)/g,
    spacing: /spacing:\s*\d[\d.]*/g,
    radius: /cornerRadius:\s*\d[\d.]*/g,
    frame: /(?:minHeight|height|minWidth|width):\s*\d[\d.]*(?=[,)])/g,
    color: /Color\(hex:\s*"#|Color\(\.sRGB|\.opacity\(0\.\d+\)/g,
};
/** A named size or ratio, `static let name: CGFloat = 15`. */
const NAMED = /static let \w+:\s*(?:CGFloat|Double)\s*=\s*-?[\d.]+\s*(?:\/\/\s*web:\s*(\S+))?/g;
const citationProblems = [];

/** Named constants without a citation, and citations that point at no file. */
function named(source, relative) {
    let count = 0;
    for (const [, cited] of source.matchAll(NAMED)) {
        if (!cited) count += 1;
        else if (!fs.existsSync(path.join(root, cited))) citationProblems.push(`${relative}: cites ${cited}, which doesn't exist.`);
    }
    return count;
}

function files(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) return files(full);
        return entry.name.endsWith('.swift') ? [full] : [];
    });
}

const counts = {};
for (const file of files(SOURCES)) {
    const relative = path.relative(root, file);
    if (EXEMPT.test(`/${relative}`)) continue;
    const source = fs.readFileSync(file, 'utf8');
    const byKind = Object.fromEntries(Object.entries(PATTERNS).map(([kind, pattern]) => [kind, (source.match(pattern) || []).length]));
    byKind.named = named(source, relative);
    const total = Object.values(byKind).reduce((sum, count) => sum + count, 0);
    if (total) counts[relative] = { total, ...byKind };
}

const budget = fs.existsSync(BUDGET) ? JSON.parse(fs.readFileSync(BUDGET, 'utf8')).files : {};
const total = Object.values(counts).reduce((sum, entry) => sum + entry.total, 0);
const problems = Object.entries(counts)
    .filter(([file, entry]) => entry.total > (budget[file] ?? 0))
    .map(([file, entry]) => `${file}: ${entry.total} hand-set sizes and colours (budget ${budget[file] ?? 0}). Take them from ComponentSpecs, the tokens or a primitive.`)
    .concat(citationProblems);

if (args.includes('--update')) {
    const files = Object.fromEntries(Object.keys(counts).sort().map((file) => [file, Math.min(counts[file].total, budget[file] ?? Infinity)]));
    fs.writeFileSync(BUDGET, `${JSON.stringify({
        about: 'Hand-set sizes and colours per FractalUI file (apple/scripts/check-native-literals.mjs). Budgets only fall.',
        total: Object.values(files).reduce((sum, count) => sum + count, 0),
        files,
    }, null, 2)}\n`);
    console.log(`Wrote ${path.relative(root, BUDGET)}: ${total} literals across ${Object.keys(counts).length} files.`);
} else if (problems.length) {
    console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
    process.exit(1);
} else {
    const budgetTotal = Object.values(budget).reduce((sum, count) => sum + count, 0);
    console.log(`Native literals: ${total} (budget ${budgetTotal})${total < budgetTotal ? ': run with --update to lower the budget' : ''}.`);
}
if (args.includes('--top')) {
    const top = Number(args[args.indexOf('--top') + 1]) || 15;
    for (const [file, entry] of Object.entries(counts).sort((a, b) => b[1].total - a[1].total).slice(0, top)) {
        console.log(`  ${String(entry.total).padStart(4)}  ${file}  ${Object.entries(entry).filter(([k, v]) => k !== 'total' && v).map(([k, v]) => `${k} ${v}`).join(', ')}`);
    }
}
