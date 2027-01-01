import { describe, expect, it } from 'vitest';

import { buildGraphPresentation, getLayoutedElements } from '../flowTreeGraphUtils';

describe('radial layout and level guides', () => {
    it('lays out radial view on concentric rings around the root with treeCenter edges', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'branch-1',
                    name: 'Branch 1',
                    type: 'LongTermGoal',
                    children: [
                        { id: 'leaf-1', name: 'Leaf 1', type: 'MidTermGoal', children: [] },
                        { id: 'leaf-2', name: 'Leaf 2', type: 'MidTermGoal', children: [] },
                    ],
                },
                {
                    id: 'branch-2',
                    name: 'Branch 2',
                    type: 'LongTermGoal',
                    children: [
                        { id: 'leaf-3', name: 'Leaf 3', type: 'MidTermGoal', children: [] },
                    ],
                },
            ],
        };

        const graph = buildGraphPresentation({
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
            layoutMode: 'radial',
        });

        const byId = new Map(graph.nodes.map((node) => [node.id, node]));
        const centerOf = (node) => ({ x: node.position.x + 15, y: node.position.y + 15 });
        const rootCenter = centerOf(byId.get('root-1'));
        const distFromRoot = (id) => {
            const c = centerOf(byId.get(id));
            return Math.hypot(c.x - rootCenter.x, c.y - rootCenter.y);
        };

        expect(byId.get('root-1').data.radialLabelAlign).toBe('center');
        expect(distFromRoot('branch-1')).toBeGreaterThan(0);
        expect(distFromRoot('branch-1')).toBeCloseTo(distFromRoot('branch-2'), 3);
        expect(distFromRoot('leaf-1')).toBeGreaterThan(distFromRoot('branch-1'));
        expect(distFromRoot('leaf-1')).toBeCloseTo(distFromRoot('leaf-3'), 3);
        expect(graph.edges.every((edge) => edge.type === 'treeCenter')).toBe(true);
        expect(graph.radialRings).toHaveLength(2);
        const branchToLeafEdge = graph.edges.find((edge) => edge.source === 'branch-1' && edge.target === 'leaf-1');
        expect(branchToLeafEdge.data.radialCurve).toBeTruthy();
        const rootToBranchEdge = graph.edges.find((edge) => edge.source === 'root-1' && edge.target === 'branch-1');
        expect(rootToBranchEdge.data.radialCurve).toBeTruthy();
    });

    it('pins skipped-level goals to their true goal-level orbit in radial mode', () => {
        const treeData = {
            id: 'root-1',
            name: 'Ultimate',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'long-1',
                    name: 'Long',
                    type: 'LongTermGoal',
                    children: [
                        {
                            id: 'mid-1',
                            name: 'Mid',
                            type: 'MidTermGoal',
                            children: [
                                { id: 'short-normal', name: 'Short Normal', type: 'ShortTermGoal', children: [] },
                            ],
                        },
                    ],
                },
                {
                    id: 'short-skipped',
                    name: 'Short Skipped',
                    type: 'ShortTermGoal',
                    children: [],
                },
            ],
        };

        const graph = buildGraphPresentation({
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
            layoutMode: 'radial',
        });

        const byId = new Map(graph.nodes.map((node) => [node.id, node]));
        const distFromRoot = (id) => {
            const node = byId.get(id);
            return Math.hypot((node.position.x + 15), (node.position.y + 15));
        };

        expect(distFromRoot('short-skipped')).toBeCloseTo(distFromRoot('short-normal'), 3);
        expect(distFromRoot('short-skipped')).toBeGreaterThan(distFromRoot('mid-1'));
        expect(byId.get('short-skipped').data.radialDepth).toBe(3);
    });

    it('aligns skipped-level goals vertically in tree view and horizontally in hierarchy view with levelGuides', () => {
        const treeData = {
            id: 'root-1',
            name: 'Ultimate',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'long-1',
                    name: 'Long',
                    type: 'LongTermGoal',
                    children: [
                        {
                            id: 'mid-1',
                            name: 'Mid',
                            type: 'MidTermGoal',
                            children: [
                                { id: 'short-normal', name: 'Short Normal', type: 'ShortTermGoal', children: [] },
                            ],
                        },
                    ],
                },
                {
                    id: 'short-skipped',
                    name: 'Short Skipped',
                    type: 'ShortTermGoal',
                    children: [],
                },
            ],
        };

        const baseArgs = {
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        };

        const treeGraph = buildGraphPresentation({ ...baseArgs, layoutMode: 'tree' });
        const treeById = new Map(treeGraph.nodes.map((node) => [node.id, node]));
        expect(treeById.get('short-skipped').position.y).toBe(treeById.get('short-normal').position.y);
        expect(treeById.get('short-skipped').position.y).toBeGreaterThan(treeById.get('mid-1').position.y);
        expect(treeGraph.levelGuides?.kind).toBe('horizontal');
        expect(treeGraph.levelGuides?.lines).toHaveLength(4);

        const hierarchyGraph = buildGraphPresentation({ ...baseArgs, layoutMode: 'hierarchy' });
        const hierarchyById = new Map(hierarchyGraph.nodes.map((node) => [node.id, node]));
        expect(hierarchyById.get('short-skipped').position.x).toBe(hierarchyById.get('short-normal').position.x);
        expect(hierarchyById.get('short-skipped').position.x).toBeGreaterThan(hierarchyById.get('mid-1').position.x);
        expect(hierarchyGraph.levelGuides?.kind).toBe('vertical');
        expect(hierarchyGraph.levelGuides?.lines).toHaveLength(4);
    });
});

describe('getLayoutedElements', () => {
    /** Lays out a tree given as parent -> children, in the page's depth-first order. */
    const layOut = (childrenOf, compact = false) => {
        const nodes = [];
        const edges = [];
        const visit = (id) => {
            nodes.push({ id, data: {} });
            (childrenOf[id] || []).forEach((child) => {
                edges.push({ id: `${id}-${child}`, source: id, target: child });
                visit(child);
            });
        };
        visit('n0');
        const layouted = getLayoutedElements(nodes, edges, compact).nodes;
        return Object.fromEntries(layouted.map((node) => [node.id, node.position]));
    };

    // Dagre threw n18 1,400px from its parent here, into the empty end of a sparse row.
    const sparseRow = {
        n0: ['n1', 'n3', 'n15'], n1: ['n2', 'n4', 'n10', 'n11'], n2: ['n7', 'n16', 'n17'], n7: ['n12', 'n18'],
        n4: ['n9', 'n13', 'n19'], n10: ['n14'], n11: ['n20'], n3: ['n5'], n5: ['n6', 'n8'], n8: ['n21'],
    };

    it('keeps leaf children beside each other under their parent', () => {
        const at = layOut(sparseRow);
        expect(at.n18.x - at.n12.x).toBe(350);
        expect((at.n12.x + at.n18.x) / 2).toBe(at.n7.x);
    });

    it.each([[false, 350], [true, 246]])('centres parents, keeps input order and never overlaps (compact: %s)', (compact, step) => {
        const at = layOut(sparseRow, compact);
        Object.entries(sparseRow).forEach(([parent, children]) => {
            expect((at[children[0]].x + at[children.at(-1)].x) / 2).toBeCloseTo(at[parent].x);
        });
        const rows = Object.groupBy(Object.values(at), (position) => position.y);
        Object.values(rows).forEach((row) => row.slice(1).forEach((position, index) => {
            expect(position.x - row[index].x).toBeGreaterThanOrEqual(step - 0.001);
        }));
    });
});
