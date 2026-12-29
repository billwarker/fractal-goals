#!/usr/bin/env node
/**
 * Writes tests/fixtures/flow_tree_layout_cases.json: goal trees laid out by the web's own tree layout
 * (src/components/flowTree/flowTreeLayout.js), so the iPhone app's port is checked against the
 * same positions. Run after changing the layout: `node scripts/export-flow-tree-layout.mjs` (`--check` in CI).
 */
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { getLayoutedElements } from '../src/components/flowTree/flowTreeLayout.js';
import { checking, writeFixture } from './lib/fixtureWriter.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');

/** A tree from nested arrays: [id, [children…]]. Nodes and edges in tree order, as the page builds them. */
function flatten(spec) {
    const nodes = [];
    const edges = [];
    const visit = ([id, children = []], parent) => {
        nodes.push(id);
        if (parent) edges.push([parent, id]);
        children.forEach((child) => visit(child, id));
    };
    visit(spec, null);
    return { nodes, edges };
}

/** A seeded tree of the given size, each node taking up to `fan` children. */
function seeded(seed, size, fan) {
    let state = seed;
    const next = () => {
        state = (state * 1103515245 + 12345) % 2147483648;
        return state / 2147483648;
    };
    const children = new Map([['n0', []]]);
    const order = ['n0'];
    for (let index = 1; index < size; index += 1) {
        const open = order.filter((id) => children.get(id).length < fan);
        const parent = open[Math.floor(next() * open.length)];
        const id = `n${index}`;
        children.get(parent).push(id);
        children.set(id, []);
        order.push(id);
    }
    const build = (id) => [id, children.get(id).map(build)];
    return build('n0');
}

const showcase = ['root', [
    ['harmony', [['drop2', [['drop2-cfb'], ['drop2-rest']]], ['ii-v-i', [['guide-tones', [['gt-c'], ['gt-f']]]]]]],
    ['repertoire', [['autumn'], ['blue-bossa', [['head', [['bars']]], ['solo']]]]],
    ['technique', [['picking']]],
]];

const trees = {
    single: ['only'],
    chain: ['a', [['b', [['c', [['d']]]]]]],
    fan: ['hub', [['1'], ['2'], ['3'], ['4'], ['5']]],
    lopsided: ['r', [['a', [['a1'], ['a2'], ['a3'], ['a4']]], ['b']]],
    showcase,
    seeded12: seeded(7, 12, 3),
    seeded30: seeded(42, 30, 4),
    sparseRow: ['r', [['wide', [['w1'], ['w2'], ['w3'], ['w4'], ['w5']]], ['mid', [['m1', [['deep1'], ['deep2']]], ['m2']]], ['leaf']]],
};

// Damaged data must still draw: every node gets a place, once.
const damaged = {
    loopsBack: { nodes: ['r', 'a', 'b', 'c'], edges: [['r', 'a'], ['a', 'b'], ['b', 'a'], ['r', 'c'], ['c', 'c']] },
    detachedLoop: { nodes: ['r', 'a', 'x', 'y'], edges: [['r', 'a'], ['x', 'y'], ['y', 'x']] },
    twoParents: { nodes: ['r', 'a', 'b', 'shared'], edges: [['r', 'a'], ['r', 'b'], ['a', 'shared'], ['b', 'shared']] },
};
const graphs = { ...Object.fromEntries(Object.entries(trees).map(([name, spec]) => [name, flatten(spec)])), ...damaged };

const cases = Object.entries(graphs).flatMap(([name, { nodes, edges }]) => [false, true].map((compact) => {
    const laid = getLayoutedElements(
        nodes.map((id) => ({ id, data: {} })),
        edges.map(([source, target]) => ({ id: `${source}-${target}`, source, target })),
        compact,
    );
    return {
        name: `${name}${compact ? ' (compact)' : ''}`,
        compact,
        nodes,
        edges,
        positions: Object.fromEntries(laid.nodes.map((node) => [node.id, [node.position.x, node.position.y]])),
    };
}));

writeFixture(root, 'flow_tree_layout_cases.json', `${JSON.stringify({
    description: 'Goal trees laid out by client/src/components/flowTree/flowTreeLayout.js (tree layout). '
        + 'Positions are each node\'s top-left icon corner. Regenerate with client/scripts/export-flow-tree-layout.mjs.',
    cases,
}, null, 2)}\n`);
if (!checking) console.log(`Wrote ${cases.length} cases`);
