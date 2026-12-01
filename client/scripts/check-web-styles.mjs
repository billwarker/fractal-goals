#!/usr/bin/env node
// The web style ratchet (planning/iphone-parity-phase-2-2026-11-30.md W2.1): counts literal CSS sizes,
// literal CSS colours, inline style={{…}} objects, and raw <button>/<input>/<select> elements per file
// under client/src, and fails when any file's count rises above client/web-style-budget.json.
// Budgets only fall: `--update` lowers them to today's counts (a file that got worse keeps its budget).
// A literal carrying `/* one-off: <reason> */` on its line is allowed without counting.
//
//   node client/scripts/check-web-styles.mjs [--update] [--top 15]
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
const require = createRequire(path.join(root, 'client/package.json'));
const espree = require('espree');
const SOURCES = path.join(root, 'client/src');
const BUDGET = path.join(root, 'client/web-style-budget.json');
const args = process.argv.slice(2);

const ONE_OFF_COMMENT = /\/\*\s*one-off:\s*\S[\s\S]*?\*\//;
const ATOMS_DIR = /\/components\/atoms\//;
const IGNORED_PATH = /\/(__tests__|gallery)\/|\.test\.(?:jsx?|tsx?)$/;
const A11Y_SKIP_PATH = /\/(admin|landing|demo)\/|\/pages\/Admin\.jsx$/;

const CSS_LENGTH_PROPS = {
    fontSize: /^\s*font-size\s*:\s*([^;]+)/,
    padding: /^\s*padding(?:-(?:top|right|bottom|left|inline|inline-start|inline-end|block|block-start|block-end))?\s*:\s*([^;]+)/,
    margin: /^\s*margin(?:-(?:top|right|bottom|left|inline|inline-start|inline-end|block|block-start|block-end))?\s*:\s*([^;]+)/,
    gap: /^\s*(?:(?:row|column)-)?gap\s*:\s*([^;]+)/,
    radius: /^\s*border-(?:(?:top|bottom)-(?:left|right)-)?radius\s*:\s*([^;]+)/,
};

const LITERAL_LENGTH = /(?<![a-zA-Z0-9_-])(?:\d*\.\d+|\d+)(?:px|rem)\b/;
const LITERAL_COLOR = /#[0-9a-fA-F]{3,8}\b|\brgba?\s*\(/g;

function walk(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) {
            if (entry.name === '__tests__' || entry.name === 'node_modules') return [];
            return walk(full);
        }
        return /\.(?:css|jsx|js)$/.test(entry.name) ? [full] : [];
    });
}

/** Strip CSS comments except we already checked ONE_OFF_COMMENT on the raw line. */
function stripComments(line) {
    return line.replace(/\/\*[\s\S]*?\*\//g, '');
}

/** Remove var(...) calls and url(...) calls so fallback/SVG-encoded tokens don't false-positive. */
function stripVarAndUrl(value) {
    let out = value.replace(/url\([^)]*\)/gi, '');
    // Iteratively strip var(...) including simple nested parens.
    let prev;
    do {
        prev = out;
        out = out.replace(/var\([^()]*\)/g, '');
    } while (out !== prev);
    return out;
}

function scanCss(source) {
    const byKind = { fontSize: 0, padding: 0, margin: 0, gap: 0, radius: 0, color: 0 };
    let inBlockComment = false;
    for (const rawLine of source.split('\n')) {
        if (ONE_OFF_COMMENT.test(rawLine)) continue;
        let line = rawLine;
        if (inBlockComment) {
            const end = line.indexOf('*/');
            if (end === -1) continue;
            line = line.slice(end + 2);
            inBlockComment = false;
        }
        line = stripComments(line);
        const open = line.indexOf('/*');
        if (open !== -1) {
            line = line.slice(0, open);
            inBlockComment = true;
        }
        if (!line.trim()) continue;

        for (const [kind, propRe] of Object.entries(CSS_LENGTH_PROPS)) {
            const match = propRe.exec(line);
            if (!match) continue;
            const cleaned = stripVarAndUrl(match[1]);
            if (LITERAL_LENGTH.test(cleaned)) byKind[kind] += 1;
        }

        // Literal colours on declarations (skip custom property definitions in case any remain).
        if (!/^\s*--[\w-]+\s*:/.test(line)) {
            const cleaned = stripVarAndUrl(line);
            const colors = cleaned.match(LITERAL_COLOR);
            if (colors) byKind.color += colors.length;
        }
    }
    return byKind;
}

function scanJsx(source, isAtom) {
    const byKind = { inlineStyle: 0, rawButton: 0, rawInput: 0, rawSelect: 0 };
    for (const rawLine of source.split('\n')) {
        if (ONE_OFF_COMMENT.test(rawLine)) continue;
        const trimmed = rawLine.trim();
        if (trimmed.startsWith('//') || trimmed.startsWith('*')) continue;

        const inline = rawLine.match(/\bstyle=\{\{/g);
        if (inline) byKind.inlineStyle += inline.length;

        if (!isAtom) {
            const buttons = rawLine.match(/<button(?:\s|>|\/|$)/g);
            if (buttons) byKind.rawButton += buttons.length;
            const inputs = rawLine.match(/<input(?:\s|>|\/|$)/g);
            if (inputs) byKind.rawInput += inputs.length;
            const selects = rawLine.match(/<select(?:\s|>|\/|$)/g);
            if (selects) byKind.rawSelect += selects.length;
        }
    }
    return byKind;
}

function jsxTagName(opening) {
    const n = opening.name;
    if (!n) return '';
    if (n.type === 'JSXIdentifier') return n.name;
    if (n.type === 'JSXMemberExpression') return `${n.object.name}.${n.property.name}`;
    return '';
}

function jsxHasAttr(opening, name) {
    return opening.attributes.some((a) => a.type === 'JSXAttribute' && a.name?.name === name);
}

function jsxGetAttrVal(opening, name, src) {
    const a = opening.attributes.find((attr) => attr.type === 'JSXAttribute' && attr.name?.name === name);
    if (!a || !a.value) return null;
    if (a.value.type === 'Literal') return String(a.value.value);
    return src.slice(a.value.start, a.value.end);
}

function jsxHasSpread(opening) {
    return opening.attributes.some((a) => a.type === 'JSXSpreadAttribute');
}

function jsxHasVisibleText(node, src) {
    for (const c of node.children || []) {
        if (c.type === 'JSXText') {
            const t = c.value.trim();
            if (t && /[A-Za-z0-9]/.test(t)) return true;
        } else if (c.type === 'JSXExpressionContainer' && c.expression && c.expression.type !== 'JSXEmptyExpression') {
            if (c.expression.type === 'ConditionalExpression') {
                // e.g. {isLoading ? <Spinner /> : 'Load more'}
                const code = src.slice(c.expression.start, c.expression.end);
                if (/[A-Za-z]{2,}/.test(code.replace(/<[^>]+>/g, ''))) return true;
            } else {
                const code = src.slice(c.expression.start, c.expression.end);
                if (!/^<|Icon|Spinner/.test(code)) return true;
            }
        } else if (c.type === 'JSXElement') {
            const t = jsxTagName(c.openingElement);
            if (!/Icon$|Spinner$/.test(t) && jsxHasVisibleText(c, src)) return true;
        } else if (c.type === 'JSXFragment') {
            if (jsxHasVisibleText(c, src)) return true;
        }
    }
    return false;
}

function scanUnnamedControls(source, relative) {
    let ast;
    try {
        ast = espree.parse(source, { ecmaVersion: 'latest', sourceType: 'module', ecmaFeatures: { jsx: true }, loc: true });
    } catch {
        return [];
    }
    const labelFors = new Set();
    function collect(node) {
        if (!node || typeof node !== 'object') return;
        if (node.type === 'JSXOpeningElement') {
            const t = jsxTagName(node);
            if (t === 'label') {
                const v = jsxGetAttrVal(node, 'htmlFor', source);
                if (v) labelFors.add(v);
            } else if (t === 'SettingsRow') {
                const v = jsxGetAttrVal(node, 'controlId', source);
                if (v) labelFors.add(v);
            }
        }
        for (const k of Object.keys(node)) {
            if (k === 'loc' || k === 'parent') continue;
            const v = node[k];
            if (Array.isArray(v)) v.forEach(collect);
            else if (v && typeof v === 'object' && v.type) collect(v);
        }
    }
    collect(ast);

    const issues = [];
    function visit(node, inLabel) {
        if (!node || typeof node !== 'object') return;
        let nextInLabel = inLabel;
        if (node.type === 'JSXElement') {
            const opening = node.openingElement;
            const t = jsxTagName(opening);
            if (t === 'label') nextInLabel = true;
            if (t === 'button' || t === 'Button' || t === 'IconButton') {
                const named = jsxHasAttr(opening, 'aria-label')
                    || jsxHasAttr(opening, 'aria-labelledby')
                    || jsxHasSpread(opening)
                    || jsxHasVisibleText(node, source);
                if (!named) {
                    issues.push(`${relative}:${opening.loc.start.line} <${t}> has no accessible name (add text, aria-label, or aria-labelledby)`);
                }
            }
            if (t === 'input' || t === 'Input' || t === 'select' || t === 'Select' || t === 'textarea' || t === 'TextArea') {
                const typeVal = jsxGetAttrVal(opening, 'type', source);
                const hidden = jsxHasAttr(opening, 'hidden')
                    || jsxGetAttrVal(opening, 'aria-hidden', source) === 'true'
                    || typeVal === 'hidden';
                if (!hidden) {
                    const idVal = jsxGetAttrVal(opening, 'id', source);
                    const named = inLabel
                        || jsxHasAttr(opening, 'aria-label')
                        || jsxHasAttr(opening, 'aria-labelledby')
                        || jsxHasAttr(opening, 'label')
                        || (idVal && (labelFors.has(idVal) || (idVal === '{id}' && labelFors.size > 0)))
                        || jsxHasSpread(opening);
                    if (!named) {
                        issues.push(`${relative}:${opening.loc.start.line} <${t}> has no accessible name (add label, aria-label, aria-labelledby, or associate a <label>)`);
                    }
                }
            }
        }
        for (const k of Object.keys(node)) {
            if (k === 'loc' || k === 'parent') continue;
            const v = node[k];
            if (Array.isArray(v)) v.forEach((c) => visit(c, nextInLabel));
            else if (v && typeof v === 'object' && v.type) visit(v, nextInLabel);
        }
    }
    visit(ast, false);
    return issues;
}

export function scanWebStyles() {
    const counts = {};
    const unnamedControls = [];
    const totalsByKind = {
        fontSize: 0,
        padding: 0,
        margin: 0,
        gap: 0,
        radius: 0,
        color: 0,
        inlineStyle: 0,
        rawButton: 0,
        rawInput: 0,
        rawSelect: 0,
    };

    for (const file of walk(SOURCES).sort()) {
        const relative = path.relative(root, file);
        if (relative === 'client/src/design-tokens.css') continue;
        if (IGNORED_PATH.test(`/${relative}`)) continue;

        const source = fs.readFileSync(file, 'utf8');
        const isAtom = ATOMS_DIR.test(`/${relative}`);
        const byKind = file.endsWith('.css')
            ? scanCss(source)
            : scanJsx(source, isAtom);

        if (file.endsWith('.jsx') && !isAtom && !A11Y_SKIP_PATH.test(`/${relative}`)) {
            unnamedControls.push(...scanUnnamedControls(source, relative));
        }

        const total = Object.values(byKind).reduce((sum, count) => sum + count, 0);
        if (total > 0) {
            counts[relative] = { total, ...byKind };
            for (const [kind, count] of Object.entries(byKind)) totalsByKind[kind] += count;
        }
    }

    const total = Object.values(counts).reduce((sum, entry) => sum + entry.total, 0);
    return { counts, total, totalsByKind, unnamedControls };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    const { counts, total, totalsByKind, unnamedControls } = scanWebStyles();
    const hasBudget = fs.existsSync(BUDGET);
    const budget = hasBudget ? JSON.parse(fs.readFileSync(BUDGET, 'utf8')).files : {};

    const problems = [
        ...Object.entries(counts)
            .filter(([file, entry]) => entry.total > (budget[file] ?? 0))
            .map(([file, entry]) => `${file}: ${entry.total} web style literals/raw controls (budget ${budget[file] ?? 0}). Use design tokens, CSS modules, or atoms (or mark with /* one-off: reason */).`),
        ...unnamedControls,
    ];

    if (args.includes('--update')) {
        const files = Object.fromEntries(
            Object.keys(counts)
                .sort()
                .map((file) => [file, hasBudget ? Math.min(counts[file].total, budget[file] ?? Infinity) : counts[file].total]),
        );
        const budgetTotal = Object.values(files).reduce((sum, count) => sum + count, 0);
        fs.writeFileSync(BUDGET, `${JSON.stringify({
            about: 'Literal CSS values, inline styles, and raw HTML controls per client/src file (client/scripts/check-web-styles.mjs). Budgets only fall.',
            total: budgetTotal,
            byKind: totalsByKind,
            files,
        }, null, 2)}\n`);
        console.log(`Wrote ${path.relative(root, BUDGET)}: ${budgetTotal} items across ${Object.keys(files).length} files.`);
        console.log(`  Breakdown: ${Object.entries(totalsByKind).map(([k, v]) => `${k} ${v}`).join(', ')}`);
    } else if (problems.length) {
        console.error(problems.map((problem) => `✗ ${problem}`).join('\n'));
        process.exit(1);
    } else {
        const budgetTotal = Object.values(budget).reduce((sum, count) => sum + count, 0);
        console.log(`Web styles: ${total} (budget ${budgetTotal})${total < budgetTotal ? ': run with --update to lower the budget' : ''}.`);
        console.log(`  Breakdown: ${Object.entries(totalsByKind).map(([k, v]) => `${k} ${v}`).join(', ')}`);
    }

    if (args.includes('--top')) {
        const top = Number(args[args.indexOf('--top') + 1]) || 15;
        for (const [file, entry] of Object.entries(counts).sort((a, b) => b[1].total - a[1].total).slice(0, top)) {
            console.log(`  ${String(entry.total).padStart(4)}  ${file}  ${Object.entries(entry).filter(([k, v]) => k !== 'total' && v).map(([k, v]) => `${k} ${v}`).join(', ')}`);
        }
    }
}
