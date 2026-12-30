#!/usr/bin/env node
/**
 * Keeps apple/components.catalog.json, the map of every web component to its iPhone equivalent
 * (planning/iphone-component-parity-system-2026-11-30.md), current with the web app.
 *
 * What it works out on every run, from the code:
 *   - each component file under client/src/components and client/src/pages (and a top-level
 *     client/src/*.jsx one of them renders, such as FlowTree.jsx), what it imports, and how many other
 *     components use it;
 *   - its layer: primitive (atoms and the shared building blocks), overlay (anything rendering a modal,
 *     menu, tooltip or side pane, and everything in components/modals), screen (pages), composite (used
 *     by three or more components) or feature;
 *   - its web fingerprint (the file and its CSS modules), which `parity-behind.mjs` compares with the
 *     fingerprint the iPhone was last checked against.
 *   - its states (parity-states.mjs): listed in full, with the recipe checkpoints that cover each, for the
 *     components in the catalogue's `stateScope`; counted for the rest (`stateSummary`).
 * What it seeds once and then leaves to people: the native type (from the `/// components/….jsx` doc
 * comment above a FractalUI view, or a `// @web <id>` marker), status, and everything else in an entry.
 *
 *   node scripts/catalog-components.mjs           # update the catalogue
 *   node scripts/catalog-components.mjs --check   # fail if it isn't current (CI)
 *   node scripts/catalog-components.mjs --screen /:rootId/goals   # a screen's component tree
 */
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { statesOf } from './lib/parityStates.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const CLIENT = join(root, 'client', 'src');
const CATALOG = join(root, 'apple', 'components.catalog.json');
const NATIVE = join(root, 'apple', 'FractalKit', 'Sources', 'FractalUI');

// The web's shared building blocks: each gets one native primitive (plan §3).
export const PRIMITIVES = new Set([
    'common/ViewToggleTabs', 'common/SidePaneHeader', 'common/SidePaneHeaderButton', 'common/SelectableCard', 'common/EmptyState',
    'common/StepContainer', 'common/SectionHeader', 'common/LoadingState', 'common/StatusState', 'common/MetaField',
    'common/CardCornerActionButton', 'common/CompletionCheckBadge', 'common/GoalNameBadge', 'common/SessionTemplateNameBadge',
    'common/SessionTemplateTypePill', 'common/ActivityTagBadges', 'common/TagChipPicker', 'common/FilterPickerField',
    'layout/HeaderButton', 'layout/MobilePageFooter', 'layout/PageHeader', 'layout/ResponsiveSidePane', 'layout/SheetHandle',
]);
// Rendering one of these makes a component an overlay: shown only on interaction (plan §4b).
const OVERLAY_TAGS = /<(Modal|DropdownMenu|Tooltip|ResponsiveSidePane|OptionSelectionModal|DeleteConfirmModal|ConfirmationModal|AlertModal)\b/;
// Not part of the signed-in phone app (PARITY.md "web only").
const WEB_ONLY = [
    [/^admin\//, 'Admin tools stay on the web'], [/^landing\//, 'The marketing site'], [/^legal\//, 'Legal pages open on the web'],
    [/^pages\/(Admin|Landing|Legal|Logs)$/, 'Not part of the signed-in phone app'], [/^logs\//, 'Admin logs stay on the web'],
    [/^settings\/(PlanPurchase|QuotaUpgradeOffer)$/, 'Plans are sold on the web only: the iPhone would need Apple in-app purchase'],
];

const read = (file) => readFileSync(file, 'utf8');
let headCommit;
/** The commit the catalogue is stamped against. */
const head = () => (headCommit ??= execFileSync('git', ['rev-parse', '--short=12', 'HEAD'], { cwd: root }).toString().trim());
const walk = (dir) => readdirSync(dir).flatMap((name) => {
    const full = join(dir, name);
    if (statSync(full).isDirectory()) return name === '__tests__' ? [] : walk(full);
    return /\.jsx$/.test(name) ? [full] : [];
});

/** "atoms/Button" for client/src/components/atoms/Button.jsx; "pages/Analytics" for a page. */
function idOf(file) {
    const rel = relative(CLIENT, file).replace(/\.jsx$/, '');
    return rel.startsWith('components/') ? rel.slice('components/'.length) : rel;
}

function resolveImport(from, spec) {
    if (!spec.startsWith('.')) return null;
    const base = resolve(dirname(from), spec);
    for (const candidate of [base, `${base}.jsx`, join(base, 'index.jsx')]) {
        if (existsSync(candidate) && statSync(candidate).isFile() && candidate.endsWith('.jsx')) return candidate;
    }
    return null;
}

/** The component file and the CSS modules it imports: what its look is made of. */
function fingerprint(file, source) {
    const hash = createHash('sha1').update(source);
    for (const [, spec] of source.matchAll(/import\s+\w+\s+from\s+['"](\.[^'"]+\.module\.css)['"]/g)) {
        const css = resolve(dirname(file), spec);
        if (existsSync(css)) hash.update(read(css));
    }
    return hash.digest('hex').slice(0, 16);
}

/**
 * What a component's measured specs (tests/fixtures/component_specs.json) depend on: its webHash and
 * those of everything it renders, plus the design tokens and global styles. When this changes, the specs
 * need extracting again.
 */
function specSourceHash(id, components) {
    const hash = createHash('sha1');
    for (const file of ['client/src/design-tokens.css', 'client/src/index.css']) hash.update(read(join(root, file)));
    const seen = new Set();
    const visit = (child) => {
        if (seen.has(child) || !components[child]) return;
        seen.add(child);
        components[child].imports.forEach(visit);
    };
    visit(id);
    for (const child of [...seen].sort()) hash.update(`${child}:${components[child].webHash}`);
    return hash.digest('hex').slice(0, 16);
}

/** Web ids whose leading doc-comment reference names more than one native type: add `// @web <id>` to the right one. */
let ambiguous = [];

/** Native types named in a `/// components/….jsx` doc comment or a `// @web <id>` marker, by web id. */
function nativeMappings(ids) {
    const byBase = new Map();
    for (const id of ids) {
        const base = id.split('/').pop();
        byBase.set(base, byBase.has(base) ? null : id);
    }
    const mappings = new Map();
    const swiftFiles = (dir) => readdirSync(dir).flatMap((name) => {
        const full = join(dir, name);
        return statSync(full).isDirectory() ? swiftFiles(full) : name.endsWith('.swift') ? [full] : [];
    });
    for (const file of swiftFiles(NATIVE)) {
        const lines = read(file).split('\n');
        let comment = [];
        for (const line of lines) {
            const trimmed = line.trim();
            if (trimmed.startsWith('///') || trimmed.startsWith('// @web')) { comment.push(trimmed); continue; }
            const declaration = trimmed.match(/^(?:public |private |fileprivate |internal )?(?:final )?(?:struct|enum|class) (\w+)/);
            if (declaration && comment.length) {
                const text = comment.join(' ');
                const marked = [...text.matchAll(/@web ([\w/]+)/g)].map((m) => m[1]);
                const named = [...text.matchAll(/(?:components\/|pages\/)?([\w/]*?)(\w+)\.jsx/g)].map((m) => {
                    const full = `${m[0].includes('pages/') ? 'pages/' : ''}${m[1]}${m[2]}`.replace(/^components\//, '');
                    return ids.has(full) ? full : byBase.get(m[2]) || null;
                });
                // A marker beats the comment's leading reference, which beats one mentioned in passing.
                const ranked = [...marked.map((id) => [id, 0]), ...named.map((id, index) => [id, index === 0 ? 1 : 2])];
                for (const [id, rank] of ranked) {
                    if (!id) continue;
                    const target = `${relative(join(root, 'apple', 'FractalKit', 'Sources'), file)}#${declaration[1]}`;
                    const best = mappings.get(id);
                    if (!best || best.rank > rank) mappings.set(id, { target, rank, ties: [] });
                    else if (best.rank === rank && best.target !== target && rank > 0) best.ties.push(target);
                }
            }
            if (trimmed && !trimmed.startsWith('@')) comment = [];
        }
    }
    ambiguous = [...mappings].filter(([, { ties }]) => ties.length).map(([id, { target, ties }]) => `${id}: ${[target, ...ties].join(', ')}`);
    return new Map([...mappings].map(([id, { target }]) => [id, target]));
}

/** Route → page id, and PARITY.md's status for each route. */
function screens() {
    const routes = read(join(CLIENT, 'FractalRoutes.jsx'));
    const pages = new Map();
    for (const [, path, element] of routes.matchAll(/<Route path="([^"]+)" element=\{(?:page\()?<(\w+)/g)) pages.set(element, path);
    const parity = read(join(root, 'apple', 'PARITY.md'));
    const status = new Map([...parity.matchAll(/^\| `(\/[^`]+)` \| ([^|]+?) \| ([^|]+?) \|$/gm)].map((m) => [m[1], m[2]]));
    return { pages, status };
}

export { fingerprint, idOf, specSourceHash, CLIENT, CATALOG, root };

/** Top-level client/src/*.jsx that a component renders (FlowTree.jsx), not the app shell around them. */
function renderedTopLevel(componentFiles) {
    const topLevel = readdirSync(CLIENT).filter((name) => name.endsWith('.jsx')).map((name) => join(CLIENT, name));
    const imported = new Set(componentFiles.flatMap((file) => [...read(file).matchAll(/from\s+['"]([^'"]+)['"]/g)]
        .map(([, spec]) => resolveImport(file, spec)).filter(Boolean)));
    return topLevel.filter((file) => imported.has(file));
}

export function buildCatalog() {
    const componentFiles = [...walk(join(CLIENT, 'components')), ...walk(join(CLIENT, 'pages'))];
    const files = [...componentFiles, ...renderedTopLevel(componentFiles)];
    const ids = new Set(files.map(idOf));
    const sources = new Map(files.map((file) => [file, read(file)]));
    const imports = new Map(files.map((file) => {
        const targets = [...sources.get(file).matchAll(/import\s+(?:[\w{},\s*]+)\s+from\s+['"]([^'"]+)['"]/g)]
            .map(([, spec]) => resolveImport(file, spec)).filter(Boolean).map(idOf);
        return [idOf(file), [...new Set(targets)].sort()];
    }));
    const usedBy = new Map([...ids].map((id) => [id, 0]));
    for (const targets of imports.values()) for (const target of targets) usedBy.set(target, (usedBy.get(target) || 0) + 1);
    const native = nativeMappings(ids);
    const { pages, status } = screens();
    const previousCatalog = existsSync(CATALOG) ? JSON.parse(read(CATALOG)) : {};
    const previous = previousCatalog.components ?? {};
    const seededCatalog = Object.keys(previous).length > 0;
    // Components whose every state must be covered (prefixes of ids): the areas being brought to parity.
    const stateScope = previousCatalog.stateScope ?? [];

    const components = {};
    // The surface recipes that open each overlay (tests/fixtures/surface_recipes.json).
    const recipes = new Map();
    const recipesFile = join(root, 'tests', 'fixtures', 'surface_recipes.json');
    if (existsSync(recipesFile)) {
        for (const recipe of JSON.parse(read(recipesFile)).recipes) {
            for (const target of [recipe.component, ...(recipe.covers || [])]) {
                (recipes.get(target) ?? recipes.set(target, []).get(target)).push(recipe.id);
            }
        }
    }
    // The states each recipe covers: `<component>#<state id>` patterns (`*` for any text), on a checkpoint
    // (covered by `<recipe>#<checkpoint>`) or on the recipe itself (by its final capture).
    const coverage = [];
    if (existsSync(recipesFile)) {
        const glob = (pattern) => new RegExp(`^${pattern.split('*').map((part) => part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('.*')}$`);
        for (const recipe of JSON.parse(read(recipesFile)).recipes) {
            for (const pattern of recipe.states || []) coverage.push([glob(pattern), recipe.id]);
            for (const step of recipe.steps) {
                for (const pattern of step.checkpoint ? step.states || [] : []) coverage.push([glob(pattern), `${recipe.id}#${step.checkpoint}`]);
            }
        }
    }
    // The gallery specimens measured for each component (tests/fixtures/component_specs.json).
    const gallery = new Map();
    const specsFile = join(root, 'tests', 'fixtures', 'component_specs.json');
    if (existsSync(specsFile)) {
        for (const [specimen, { component }] of Object.entries(JSON.parse(read(specsFile)).specimens)) {
            (gallery.get(component) ?? gallery.set(component, []).get(component)).push(specimen);
        }
    }
    for (const file of [...files].sort()) {
        const id = idOf(file);
        const source = sources.get(file);
        const overlay = id.startsWith('modals/') || OVERLAY_TAGS.test(source);
        const auto = id.startsWith('pages/') ? 'screen'
            : id.startsWith('atoms/') || PRIMITIVES.has(id) ? 'primitive'
                : overlay ? 'overlay'
                    : (usedBy.get(id) || 0) >= 3 ? 'composite' : 'feature';
        const route = id.startsWith('pages/') ? pages.get(id.slice('pages/'.length)) : undefined;
        const webOnly = WEB_ONLY.find(([pattern]) => pattern.test(id));
        const before = previous[id] || {};
        const seededStatus = webOnly ? 'web-only'
            : route && status.get(route) === 'web only' ? 'web-only'
                : route && status.get(route) === 'web' ? 'missing'
                    : native.has(id) || (route && ['native', 'in progress'].includes(status.get(route))) ? 'partial' : 'missing';
        components[id] = {
            web: relative(root, file),
            layer: before.layerOverride || auto,
            ...(before.layerOverride ? { layerOverride: before.layerOverride } : {}),
            ...(route ? { route } : {}),
            ...(overlay ? { overlay: true } : {}),
            usedBy: usedBy.get(id) || 0,
            imports: imports.get(id),
            webHash: fingerprint(file, source),
            native: before.native ?? native.get(id) ?? null,
            ...(before.coveredBy ? { coveredBy: before.coveredBy } : {}),
            status: before.status ?? seededStatus,
            ...(webOnly && !before.reason ? { reason: webOnly[1] } : before.reason ? { reason: before.reason } : {}),
            ...(recipes.has(id) ? { recipes: recipes.get(id) } : {}),
            ...(gallery.has(id) ? { gallery: gallery.get(id) } : {}),
            // The fingerprint the iPhone last matched: seeded from today's for anything already built when the
            // catalogue was first written, so web changes from then on show as "iPhone behind"; replaced by a
            // scored stamp once diffed. A component catalogued later starts unverified: it has never been
            // checked against the iPhone, so the cross-platform gate asks for a stamp (parity-stamp.mjs).
            verified: before.verified ?? (!seededCatalog && (native.has(id) || (route && ['native', 'in progress'].includes(status.get(route))))
                ? { webHash: fingerprint(file, source), commit: head(), method: 'mapped', date: new Date().toISOString().slice(0, 10) } : null),
            ...stateFields(id, file, source, before, stateScope, coverage),
            enhancements: before.enhancements ?? [],
            deviations: before.deviations ?? [],
            webDebt: before.webDebt ?? [],
        };
    }
    // Entries covered by a larger native view inherit their owner's status.
    for (const entry of Object.values(components)) {
        if (entry.coveredBy && components[entry.coveredBy]) {
            entry.status = components[entry.coveredBy].status;
        }
    }
    return { components, stateScope };
}

/** Whether a component is in the state scope. */
export const inStateScope = (id, scope) => scope.some((prefix) => id === prefix || id.startsWith(prefix));

/**
 * A component's states: in the scope, each with what covers it (`coveredBy`) or the decision recorded for it
 * (`stateDecisions`: n/a-touch, n/a-phone or an approved deviation, each with a reason); elsewhere, the count.
 */
function stateFields(id, file, source, before, scope, coverage) {
    const decisions = before.stateDecisions ?? {};
    const states = statesOf(file, source).map((state) => {
        const key = `${id}#${state.id}`;
        const coveredBy = [...new Set(coverage.filter(([pattern]) => pattern.test(key)).map(([, by]) => by))];
        const decision = decisions[state.id]?.decision ?? state.decision;
        return { ...state, ...(decision ? { decision } : {}), ...(coveredBy.length ? { coveredBy } : {}) };
    });
    const uncovered = states.filter((state) => !state.decision && !state.coveredBy).length;
    return {
        ...(inStateScope(id, scope) ? { states } : { stateSummary: { total: states.length, uncovered } }),
        ...(Object.keys(decisions).length ? { stateDecisions: decisions } : {}),
    };
}

function serialize(catalog) {
    const counts = {};
    for (const entry of Object.values(catalog.components)) {
        counts[entry.layer] ??= {};
        const bucket = entry.coveredBy ? 'covered' : entry.status;
        counts[entry.layer][bucket] = (counts[entry.layer][bucket] || 0) + 1;
    }
    return `${JSON.stringify({
        source: 'client/scripts/catalog-components.mjs (planning/iphone-component-parity-system-2026-11-30.md)',
        summary: counts,
        stateScope: catalog.stateScope,
        components: catalog.components,
    }, null, 2)}\n`;
}

/** Without the seeding date, so --check doesn't fail on a new day. */
const comparable = (text) => text.replace(/"date": "\d{4}-\d{2}-\d{2}"/g, '"date": ""');

function printScreen(route, catalog) {
    const entries = catalog.components;
    const page = Object.entries(entries).find(([, entry]) => entry.route === route);
    if (!page) { console.error(`No page has the route ${route}`); process.exit(1); }
    const seen = new Set();
    const visit = (id, depth) => {
        const entry = entries[id];
        if (!entry || seen.has(id)) return;
        seen.add(id);
        const target = entry.native ? `  → ${entry.native}` : entry.coveredBy ? `  → covered by ${entry.coveredBy}` : '';
        console.log(`${'  '.repeat(depth)}${id}  [${entry.layer}, ${entry.status}]${target}`);
        entry.imports.forEach((child) => visit(child, depth + 1));
    };
    visit(page[0], 0);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    const catalog = buildCatalog();
    const text = serialize(catalog);
    const screenIndex = process.argv.indexOf('--screen');
    if (screenIndex > 0) {
        printScreen(process.argv[screenIndex + 1], catalog);
    } else if (process.argv.includes('--check')) {
        const current = existsSync(CATALOG) ? read(CATALOG) : '';
        if (comparable(current) !== comparable(text)) {
            console.error('apple/components.catalog.json is out of date: run `./run-tests.sh sync-generated` and review the new entries.');
            process.exit(1);
        }
        console.log(`Component catalogue current: ${Object.keys(catalog.components).length} components.`);
    } else {
        writeFileSync(CATALOG, text);
        console.log(`Wrote apple/components.catalog.json: ${Object.keys(catalog.components).length} components.`);
        console.log(JSON.parse(text).summary);
        if (ambiguous.length) console.log(`Mark the native type with \`// @web <id>\` for:\n  ${ambiguous.join('\n  ')}`);
    }
}
