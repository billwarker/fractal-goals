import dagre from '@dagrejs/dagre';

export const FLOWTREE_LAYOUT_NODE_DIMENSIONS = {
    compact: { width: 190, height: 70 },
    regular: { width: 250, height: 80 },
};

const GOAL_TYPE_RING_RANK = {
    UltimateGoal: 0,
    LongTermGoal: 1,
    MidTermGoal: 2,
    ShortTermGoal: 3,
    ImmediateGoal: 4,
};

const getGoalRingRank = (node) => {
    const candidates = [node?.goalType, node?.data?.type, node?.type];
    for (const candidate of candidates) {
        if (candidate && Object.prototype.hasOwnProperty.call(GOAL_TYPE_RING_RANK, candidate)) {
            return GOAL_TYPE_RING_RANK[candidate];
        }
    }
    return null;
};

const buildOrderedTreeStructure = (nodes, edges) => {
    const childrenById = new Map();
    const incomingIds = new Set();
    const nodeOrder = new Map(nodes.map((node, index) => [node.id, index]));
    const nodeById = new Map(nodes.map((node) => [node.id, node]));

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
    const effectiveRoots = roots.length > 0 ? [...roots] : (nodes.length > 0 ? [nodes[0].id] : []);
    const rootRanks = effectiveRoots
        .map((rootId) => getGoalRingRank(nodeById.get(rootId)))
        .filter((rank) => rank != null);
    const baseLevelRank = rootRanks.length > 0 ? Math.min(...rootRanks) : 0;

    return { childrenById, nodeById, roots, effectiveRoots, baseLevelRank };
};

export const getLayoutedElements = (nodes, edges, direction = 'TB', compact = false) => {
    const dagreGraph = new dagre.graphlib.Graph();
    dagreGraph.setDefaultEdgeLabel(() => ({}));

    const { width: nodeWidth, height: nodeHeight } = compact
        ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
        : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
    const iconSize = compact ? 22 : 30;
    const ranksep = compact ? 70 : 100;

    dagreGraph.setGraph({
        rankdir: direction,
        nodesep: compact ? 56 : 100,
        ranksep,
        marginx: compact ? 16 : 50,
        marginy: compact ? 20 : 50,
    });

    nodes.forEach((node) => {
        dagreGraph.setNode(node.id, { width: nodeWidth, height: nodeHeight });
    });

    edges.forEach((edge) => {
        dagreGraph.setEdge(edge.source, edge.target);
    });

    // Keep siblings in insertion order (children are pre-sorted by the level's
    // sort_children_by). This also reproduces the pre-@dagrejs/dagre layout exactly.
    dagre.layout(dagreGraph, { disableOptimalOrderHeuristic: true });

    const { childrenById, nodeById, effectiveRoots, baseLevelRank } = buildOrderedTreeStructure(nodes, edges);
    const hasTypedGoalNodes = nodes.some((node) => getGoalRingRank(node) != null);
    const levelDepthById = new Map();
    const visited = new Set();

    const assignLevelDepth = (nodeId, hopDepth, parentLevelDepth = -1) => {
        if (visited.has(nodeId)) return;
        visited.add(nodeId);
        const explicitRank = getGoalRingRank(nodeById.get(nodeId));
        const levelDepth = explicitRank != null
            ? Math.max(parentLevelDepth + 1, explicitRank - baseLevelRank)
            : hopDepth;
        levelDepthById.set(nodeId, levelDepth);
        (childrenById.get(nodeId) || []).forEach((childId) => assignLevelDepth(childId, hopDepth + 1, levelDepth));
    };

    effectiveRoots.forEach((rootId) => assignLevelDepth(rootId, 0, -1));
    nodes.forEach((node) => assignLevelDepth(node.id, 0, -1));

    const rootNodePos = effectiveRoots.length > 0 ? dagreGraph.node(effectiveRoots[0]) : null;
    const baseY = rootNodePos ? (rootNodePos.y - iconSize / 2) : (compact ? 20 : 50);
    const rowStep = nodeHeight + ranksep;

    let minX = Infinity;
    let maxX = -Infinity;
    let maxLevelDepth = 0;

    const layoutedNodes = nodes.map((node) => {
        const nodeWithPosition = dagreGraph.node(node.id);
        const levelDepth = levelDepthById.get(node.id) || 0;
        if (levelDepth > maxLevelDepth) maxLevelDepth = levelDepth;
        const x = nodeWithPosition.x - iconSize / 2;
        const y = direction === 'TB' && hasTypedGoalNodes
            ? baseY + (levelDepth * rowStep)
            : nodeWithPosition.y - iconSize / 2;
        minX = Math.min(minX, x);
        maxX = Math.max(maxX, x + nodeWidth);
        return {
            ...node,
            position: { x, y },
            levelDepth,
        };
    });

    const levelGuides = direction === 'TB' && layoutedNodes.length > 0
        ? {
            kind: 'horizontal',
            minX: Number.isFinite(minX) ? minX : 0,
            maxX: Number.isFinite(maxX) ? maxX : nodeWidth,
            lines: Array.from({ length: maxLevelDepth + 1 }, (_, depth) => ({
                depth,
                levelRank: baseLevelRank + depth,
                position: baseY + (depth * rowStep) + 15,
            })),
        }
        : null;

    return { nodes: layoutedNodes, edges, levelGuides };
};

export const getHierarchyLayoutedElements = (nodes, edges, compact = false) => {
    const { childrenById, nodeById, roots, baseLevelRank } = buildOrderedTreeStructure(nodes, edges);

    const rowById = new Map();
    const depthById = new Map();
    const visited = new Set();
    let rowIndex = 0;
    let maxDepth = 0;

    const visit = (nodeId, hopDepth, parentLevelDepth = -1) => {
        if (visited.has(nodeId)) return;
        visited.add(nodeId);
        const explicitRank = getGoalRingRank(nodeById.get(nodeId));
        const levelDepth = explicitRank != null
            ? Math.max(parentLevelDepth + 1, explicitRank - baseLevelRank)
            : hopDepth;
        rowById.set(nodeId, rowIndex);
        depthById.set(nodeId, levelDepth);
        if (levelDepth > maxDepth) maxDepth = levelDepth;
        rowIndex += 1;

        (childrenById.get(nodeId) || []).forEach((childId) => visit(childId, hopDepth + 1, levelDepth));
    };

    roots.forEach((rootId) => visit(rootId, 0, -1));
    nodes.forEach((node) => visit(node.id, 0, -1));

    const depthIndent = compact ? 28 : 44;
    const rowHeight = compact ? 84 : 72;
    const originX = compact ? 24 : 56;
    const originY = compact ? 32 : 48;

    const layoutedNodes = nodes.map((node) => {
        const levelDepth = depthById.get(node.id) || 0;
        return {
            ...node,
            position: {
                x: originX + (levelDepth * depthIndent),
                y: originY + ((rowById.get(node.id) || 0) * rowHeight),
            },
            levelDepth,
        };
    });

    const layoutedEdges = edges.map((edge) => ({
        ...edge,
        type: 'step',
        className: [edge.className, 'hierarchy-edge'].filter(Boolean).join(' '),
    }));

    const levelGuides = layoutedNodes.length > 0
        ? {
            kind: 'vertical',
            minY: originY,
            maxY: originY + (Math.max(rowIndex - 1, 0) * rowHeight) + 22,
            lines: Array.from({ length: maxDepth + 1 }, (_, depth) => ({
                depth,
                levelRank: baseLevelRank + depth,
                position: originX + (depth * depthIndent) + 11,
            })),
        }
        : null;

    return { nodes: layoutedNodes, edges: layoutedEdges, levelGuides };
};

export const getRadialLayoutedElements = (nodes, edges, compact = false) => {
    const { childrenById, nodeById, effectiveRoots, baseLevelRank } = buildOrderedTreeStructure(nodes, edges);

    const depthById = new Map();
    const weightById = new Map();
    const visitedWeight = new Set();

    const computeWeight = (nodeId, hopDepth, parentRingDepth = -1) => {
        if (visitedWeight.has(nodeId)) return 0;
        visitedWeight.add(nodeId);

        const explicitRank = getGoalRingRank(nodeById.get(nodeId));
        const ringDepth = explicitRank != null
            ? Math.max(parentRingDepth + 1, explicitRank - baseLevelRank)
            : hopDepth;
        depthById.set(nodeId, ringDepth);

        const children = childrenById.get(nodeId) || [];
        if (children.length === 0) {
            weightById.set(nodeId, 1);
            return 1;
        }
        let sum = 0;
        children.forEach((childId) => {
            sum += computeWeight(childId, hopDepth + 1, ringDepth);
        });
        const weight = Math.max(sum, 1);
        weightById.set(nodeId, weight);
        return weight;
    };

    effectiveRoots.forEach((rootId) => computeWeight(rootId, 0, -1));
    nodes.forEach((node) => {
        if (!visitedWeight.has(node.id)) {
            effectiveRoots.push(node.id);
            computeWeight(node.id, 0, -1);
        }
    });

    const angleById = new Map();
    const visitedAngle = new Set();

    const assignAngles = (nodeId, startAngle, endAngle) => {
        if (visitedAngle.has(nodeId)) return;
        visitedAngle.add(nodeId);
        const midAngle = (startAngle + endAngle) / 2;
        angleById.set(nodeId, midAngle);

        const children = (childrenById.get(nodeId) || []).filter((id) => !visitedAngle.has(id));
        if (children.length === 0) return;

        const totalWeight = children.reduce((acc, childId) => acc + (weightById.get(childId) || 1), 0) || 1;
        const equalShare = 1 / children.length;
        // Blend leaf-proportional allocation with a uniform floor so small branches next to
        // large subtrees still get enough angular separation for readable labels.
        const uniformFloor = 0.25;
        let cursor = startAngle;
        children.forEach((childId) => {
            const proportional = (weightById.get(childId) || 1) / totalWeight;
            const fraction = ((1 - uniformFloor) * proportional) + (uniformFloor * equalShare);
            const share = fraction * (endAngle - startAngle);
            assignAngles(childId, cursor, cursor + share);
            cursor += share;
        });
    };

    const startOffset = -Math.PI / 2;
    const totalRootWeight = effectiveRoots.reduce((acc, id) => acc + (weightById.get(id) || 1), 0) || 1;
    let rootCursor = startOffset;
    effectiveRoots.forEach((rootId) => {
        const share = ((weightById.get(rootId) || 1) / totalRootWeight) * (2 * Math.PI);
        assignAngles(rootId, rootCursor, rootCursor + share);
        rootCursor += share;
    });

    const anglesByDepth = new Map();
    let maxDepth = 0;
    depthById.forEach((depth, nodeId) => {
        if (depth > maxDepth) maxDepth = depth;
        if (!anglesByDepth.has(depth)) anglesByDepth.set(depth, []);
        anglesByDepth.get(depth).push(angleById.get(nodeId) ?? startOffset);
    });

    const baseRingStep = compact ? 220 : 320;
    const emptyRingStep = compact ? 95 : 135;
    const minArcSpacing = compact ? 150 : 215;
    const verticalClearance = compact ? 95 : 125;
    const horizontalClearance = compact ? 155 : 225;
    const radiusByDepth = [0];
    for (let depth = 1; depth <= maxDepth; depth += 1) {
        const ringAngles = (anglesByDepth.get(depth) || []).slice().sort((a, b) => a - b);
        if (ringAngles.length === 0) {
            radiusByDepth[depth] = radiusByDepth[depth - 1] + emptyRingStep;
            continue;
        }
        const count = ringAngles.length;
        const circumferenceRadius = (count * minArcSpacing) / (2 * Math.PI);

        let gapRadius = 0;
        if (ringAngles.length >= 2) {
            for (let i = 0; i < ringAngles.length; i += 1) {
                const current = ringAngles[i];
                const next = i + 1 < ringAngles.length
                    ? ringAngles[i + 1]
                    : ringAngles[0] + (2 * Math.PI);
                const gap = Math.max(next - current, 0.12);
                const mid = (current + next) / 2;
                const needed = (verticalClearance * Math.abs(Math.cos(mid)))
                    + (horizontalClearance * Math.abs(Math.sin(mid)));
                gapRadius = Math.max(gapRadius, needed / gap);
            }
        }

        const minRadius = radiusByDepth[depth - 1] + baseRingStep;
        const maxRadius = radiusByDepth[depth - 1] + (baseRingStep * 2.4);
        radiusByDepth[depth] = Math.min(maxRadius, Math.max(minRadius, circumferenceRadius, gapRadius));
    }

    const halfIcon = 15;
    const layoutedNodes = nodes.map((node) => {
        const depth = depthById.get(node.id) || 0;
        const angle = angleById.get(node.id) ?? startOffset;
        const radius = effectiveRoots.length > 1 && depth === 0
            ? baseRingStep * 0.5
            : (radiusByDepth[depth] || 0);
        const centerX = radius * Math.cos(angle);
        const centerY = radius * Math.sin(angle);

        let radialLabelAlign = 'right';
        if (depth === 0 && effectiveRoots.length === 1) {
            radialLabelAlign = 'center';
        } else if (Math.cos(angle) < -0.05) {
            radialLabelAlign = 'left';
        }

        return {
            ...node,
            position: {
                x: centerX - halfIcon,
                y: centerY - halfIcon,
            },
            radialLabelAlign,
            radialDepth: depth,
            radialPolar: {
                radius,
                angle,
                depth,
            },
        };
    });

    const radialRings = [];
    for (let depth = 1; depth <= maxDepth; depth += 1) {
        if (radiusByDepth[depth] > 0) {
            radialRings.push({
                depth,
                levelRank: baseLevelRank + depth,
                radius: radiusByDepth[depth],
            });
        }
    }

    return {
        nodes: layoutedNodes,
        edges,
        radialRings,
        levelGuides: radialRings.length > 0 ? { kind: 'radial', rings: radialRings } : null,
    };
};

