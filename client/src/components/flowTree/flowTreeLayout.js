export const FLOWTREE_LAYOUT_NODE_DIMENSIONS = {
    compact: { width: 190, height: 70 },
    regular: { width: 250, height: 80 },
};

/**
 * Lay out the goal tree top to bottom. Subtrees keep their input order (children are pre-sorted by the
 * level's sort_children_by), sit as close as their outlines allow, and each parent is centred over its
 * children. Ported to the iPhone as TreeLayout.swift.
 */
export const getLayoutedElements = (nodes, edges, compact = false) => {
    const { width, height } = compact
        ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
        : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
    const iconSize = compact ? 22 : 30;
    const columnStep = width + (compact ? 56 : 100);
    const rowStep = height + (compact ? 70 : 100);
    const marginX = compact ? 16 : 50;
    const marginY = compact ? 20 : 50;

    const childrenById = new Map(nodes.map((node) => [node.id, []]));
    const childIds = new Set();
    edges.forEach(({ source, target }) => {
        if (!childrenById.has(source) || !childrenById.has(target)) return;
        childrenById.get(source).push(target);
        childIds.add(target);
    });

    // Every node is placed once, under the first parent that reaches it, so an edge that loops back is left out.
    // A loop that nothing leads to starts at its first node.
    const roots = [];
    const branches = new Map();
    const claim = (id) => {
        branches.set(id, []);
        childrenById.get(id).forEach((childId) => {
            if (branches.has(childId)) return;
            branches.get(id).push(childId);
            claim(childId);
        });
    };
    const claimRoot = (id) => {
        if (branches.has(id)) return;
        roots.push(id);
        claim(id);
    };
    nodes.filter((node) => !childIds.has(node.id)).forEach((node) => claimRoot(node.id));
    nodes.forEach((node) => claimRoot(node.id));

    // Each node's x relative to its parent.
    const offsets = new Map();

    /** Place subtrees side by side; returns the leftmost and rightmost x at each depth of the group. */
    const placeSiblings = (ids) => {
        const outlines = ids.map(measure);
        const gap = (i, j) => {
            const shared = Math.min(outlines[i].length, outlines[j].length);
            let distance = 0;
            for (let depth = 0; depth < shared; depth += 1) {
                distance = Math.max(distance, outlines[i][depth].right - outlines[j][depth].left + columnStep);
            }
            return distance;
        };
        const gaps = ids.map((_, j) => ids.slice(0, j).map((__, i) => gap(i, j)));

        // Pack towards the left, then towards the right; the average spreads small subtrees evenly
        // between large ones and still keeps every gap.
        const packedLeft = [];
        ids.forEach((_, j) => {
            packedLeft.push(Math.max(0, ...gaps[j].map((distance, i) => packedLeft[i] + distance)));
        });
        const packedRight = ids.map(() => packedLeft.at(-1));
        for (let j = ids.length - 1; j > 0; j -= 1) {
            gaps[j].forEach((distance, i) => {
                packedRight[i] = Math.min(packedRight[i], packedRight[j] - distance);
            });
        }
        const xs = ids.map((_, i) => (packedLeft[i] + packedRight[i]) / 2);
        const centre = (xs[0] + xs.at(-1)) / 2;

        const merged = [];
        ids.forEach((id, i) => {
            const offset = xs[i] - centre;
            offsets.set(id, offset);
            outlines[i].forEach(({ left, right }, depth) => {
                const row = merged[depth] || { left: Infinity, right: -Infinity };
                merged[depth] = {
                    left: Math.min(row.left, left + offset),
                    right: Math.max(row.right, right + offset),
                };
            });
        });
        return merged;
    };

    const measure = (id) => {
        const children = branches.get(id);
        return [{ left: 0, right: 0 }, ...(children.length ? placeSiblings(children) : [])];
    };

    const outline = roots.length ? placeSiblings(roots) : [];
    const originX = marginX + (width / 2) - (outline.length ? Math.min(...outline.map((row) => row.left)) : 0);

    const positions = new Map();
    const position = (id, parentX, depth) => {
        const x = parentX + offsets.get(id);
        positions.set(id, {
            x: x - (iconSize / 2),
            y: marginY + (depth * rowStep) + (height / 2) - (iconSize / 2),
        });
        branches.get(id).forEach((childId) => position(childId, x, depth + 1));
    };
    roots.forEach((id) => position(id, originX, 0));

    return { nodes: nodes.map((node) => ({ ...node, position: positions.get(node.id) })), edges };
};

export const getHierarchyLayoutedElements = (nodes, edges, compact = false) => {
    const childrenById = new Map();
    const incomingIds = new Set();
    const nodeOrder = new Map(nodes.map((node, index) => [node.id, index]));

    nodes.forEach((node) => childrenById.set(node.id, []));
    edges.forEach((edge) => {
        if (!childrenById.has(edge.source) || !childrenById.has(edge.target)) return;
        childrenById.get(edge.source).push(edge.target);
        incomingIds.add(edge.target);
    });

    childrenById.forEach((children) => {
        children.sort((a, b) => (nodeOrder.get(a) ?? 0) - (nodeOrder.get(b) ?? 0));
    });

    const roots = nodes
        .filter((node) => !incomingIds.has(node.id))
        .map((node) => node.id);

    const rowById = new Map();
    const depthById = new Map();
    const visited = new Set();
    let rowIndex = 0;

    const visit = (nodeId, depth) => {
        if (visited.has(nodeId)) return;
        visited.add(nodeId);
        rowById.set(nodeId, rowIndex);
        depthById.set(nodeId, depth);
        rowIndex += 1;

        (childrenById.get(nodeId) || []).forEach((childId) => visit(childId, depth + 1));
    };

    roots.forEach((rootId) => visit(rootId, 0));
    nodes.forEach((node) => visit(node.id, 0));

    const depthIndent = compact ? 28 : 44;
    const rowHeight = compact ? 84 : 72;
    const originX = compact ? 24 : 56;
    const originY = compact ? 32 : 48;

    const layoutedNodes = nodes.map((node) => ({
        ...node,
        position: {
            x: originX + ((depthById.get(node.id) || 0) * depthIndent),
            y: originY + ((rowById.get(node.id) || 0) * rowHeight),
        },
    }));

    const layoutedEdges = edges.map((edge) => ({
        ...edge,
        type: 'step',
        className: [edge.className, 'hierarchy-edge'].filter(Boolean).join(' '),
    }));

    return { nodes: layoutedNodes, edges: layoutedEdges };
};

