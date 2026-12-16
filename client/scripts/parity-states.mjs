#!/usr/bin/env node
// The states a web component can be in, read from its source (planning/iphone-state-parity-2026-12-08.md §1):
// what the iPhone must also show, beyond the component's resting look. Features and components were listed;
// states never were, so selection highlights, hints that appear on focus, compare and edit modes, and content
// that only shows for some data reached the phone unchecked.
//
//   shows   an element rendered only when a condition holds (`{cond && <…>}`, `{cond ? <…> : …}`)
//   class   a class switched by a condition (`cond && styles.x`, `cond ? styles.x : …`, `[styles.x]: cond`)
//   attr    a state attribute (`aria-selected={…}`, `aria-expanded`, `aria-pressed`, `aria-invalid`, `data-state`…)
//   css     a rule in its CSS modules that applies only in a state (`:focus-within`, `:disabled`, `[aria-…]`,
//           `[data-…]`). Recorded as not applying to touch (`n/a-touch`): anything needing `:hover`, and a
//           keyboard focus ring (`:focus-visible` on anything but a text field, which a tap never shows)
//   motion  a `@keyframes` animation in its CSS modules
//   message text that announces itself (`role="alert"`, `role="status"`, `aria-live`)
//
// Each state's id is made from what it is (`shows:preference.mode === 'schedule'`), not where it is, so it
// survives edits around it. catalog-components.mjs writes them into each catalogue entry, with the recipe
// checkpoints that cover them (a checkpoint's `states`) and the decisions people record (`stateDecisions`).
//
//   node scripts/parity-states.mjs <component-id>…          a component's states
//   node scripts/parity-states.mjs --screen /:rootId/goals   every state on a screen, by component
//   node scripts/parity-states.mjs --screen modals/SettingsModal   …or under any component
import { join } from 'node:path';

import { buildCatalog, root } from './catalog-components.mjs';
import { statesOf } from './lib/parityStates.mjs';

const { components } = buildCatalog();
const args = process.argv.slice(2);
let ids = args.filter((arg) => !arg.startsWith('--'));
const screen = args.indexOf('--screen');
if (screen >= 0) {
    const route = args[screen + 1];
    ids = ids.filter((id) => id !== route);
    const page = components[route] ? route : Object.entries(components).find(([, entry]) => entry.route === route)?.[0];
    if (!page) { console.error(`No page has the route ${route}, and no component is called that`); process.exit(1); }
    const seen = new Set();
    const visit = (id) => {
        if (seen.has(id) || !components[id]) return;
        seen.add(id);
        components[id].imports.forEach(visit);
    };
    visit(page);
    ids = [...seen];
}
let total = 0;
let open = 0;
for (const id of ids) {
    const entry = components[id];
    if (!entry) { console.error(`No component ${id}`); continue; }
    const states = entry.states ?? statesOf(join(root, entry.web));
    if (!states.length) continue;
    console.log(`${id} (${states.length})`);
    for (const state of states) {
        const status = state.decision ? `[${state.decision}]` : state.coveredBy?.length ? `[covered: ${state.coveredBy.join(', ')}]` : '[uncovered]';
        if (!state.decision && !state.coveredBy?.length) open += 1;
        console.log(`  ${status.padEnd(14)} ${state.id}  (${state.source})`);
    }
    total += states.length;
}
console.log(`${total} states, ${open} uncovered.`);
