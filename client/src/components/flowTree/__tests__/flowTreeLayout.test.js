// @vitest-environment node
import { describe, expect, it } from 'vitest';

import { getLayoutedElements } from '../flowTreeLayout';

const layout = (ids, pairs) => getLayoutedElements(
    ids.map((id) => ({ id })), pairs.map(([source, target]) => ({ source, target })),
).nodes.map((node) => node.position);

describe('getLayoutedElements', () => {
    it.each([
        ['an edge that loops back', ['r', 'a', 'b'], [['r', 'a'], ['a', 'b'], ['b', 'a']]],
        ['a loop with no way in', ['r', 'x', 'y'], [['x', 'y'], ['y', 'x']]],
        ['a goal under itself', ['r'], [['r', 'r']]],
    ])('places every goal in its own spot despite %s', (_, ids, pairs) => {
        const positions = layout(ids, pairs);
        positions.forEach(({ x, y }) => expect([x, y].every(Number.isFinite)).toBe(true));
        expect(new Set(positions.map(({ x, y }) => `${x},${y}`)).size).toBe(ids.length);
    });

    it('lays out nothing', () => {
        expect(layout([], [])).toEqual([]);
    });
});
