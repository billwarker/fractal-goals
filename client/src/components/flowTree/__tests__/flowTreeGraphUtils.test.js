// @vitest-environment node
import { buildGraphPresentation, getLayoutedElements } from '../flowTreeGraphUtils';

describe('buildGraphPresentation', () => {
    it('limits the graph to an explicit program lineage scope', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'program-parent',
                    name: 'Program Parent',
                    type: 'LongTermGoal',
                    children: [{ id: 'program-child', name: 'Program Child', type: 'MidTermGoal', children: [] }],
                },
                { id: 'outside', name: 'Outside Goal', type: 'LongTermGoal', children: [] },
            ],
        };

        const graph = buildGraphPresentation({
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            allowedGoalIds: new Set(['root-1', 'program-parent', 'program-child']),
            programs: [],
            isMobile: false,
        });

        expect(graph.nodes.map((node) => node.id)).toEqual(['root-1', 'program-parent', 'program-child']);
        expect(graph.edges.map((edge) => edge.id)).toEqual(['root-1-program-parent', 'program-parent-program-child']);
    });

    it('numbers sequence steps and links them with one arrow beneath node text', () => {
        const step = (id, position) => ({
            id, name: id, type: 'LongTermGoal', sequence_track_id: 'track-1', sequence_position: position, children: [],
        });
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [step('second', 2), step('first', 1), { id: 'loose', name: 'Loose', type: 'LongTermGoal', children: [] }],
        };

        const graph = buildGraphPresentation({
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            programs: [],
            isMobile: false,
        });

        const positionOf = (id) => graph.nodes.find((node) => node.id === id).data.sequencePosition;
        expect([positionOf('first'), positionOf('second'), positionOf('loose'), positionOf('root-1')]).toEqual([1, 2, null, null]);
        const arrows = graph.edges.filter((edge) => edge.type === 'sequence');
        expect(arrows).toHaveLength(1);
        expect(arrows[0]).toMatchObject({ source: 'first', target: 'second', zIndex: 0 });
        expect(arrows[0].style.strokeDasharray).toBe('5 5');
    });

    it('defaults FlowTree presentation nodes to tree layout mode', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'goal-1',
                    name: 'Child Goal',
                    type: 'LongTermGoal',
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
            sessions: [],
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        expect(graph.nodes.every((node) => node.data.layoutMode === 'tree')).toBe(true);
        expect(graph.edges.some((edge) => edge.type === 'step')).toBe(false);
    });

    it('dims paused goals when fade inactive branches is enabled even without recent evidence', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'goal-1',
                    name: 'Paused Goal',
                    type: 'LongTermGoal',
                    paused: true,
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
            viewSettings: { fadeInactiveBranches: true },
            sessions: [],
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        const pausedNode = graph.nodes.find((node) => node.id === 'goal-1');
        const pausedEdge = graph.edges.find((edge) => edge.target === 'goal-1');

        expect(pausedNode?.style?.opacity).toBe(0.34);
        expect(pausedEdge?.style?.opacity).toBe(0.26);
    });

    it('hides inactive goals while keeping active lineage visible', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'active-parent',
                    name: 'Active Parent',
                    type: 'LongTermGoal',
                    children: [
                        {
                            id: 'active-leaf',
                            name: 'Active Leaf',
                            type: 'MidTermGoal',
                            children: [],
                        },
                    ],
                },
                {
                    id: 'inactive-goal',
                    name: 'Inactive Goal',
                    type: 'LongTermGoal',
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
            viewSettings: { hideInactiveGoals: true },
            sessions: [],
            evidenceGoalIds: new Set(['active-leaf']),
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        expect(graph.nodes.map((node) => node.id)).toEqual([
            'root-1',
            'active-parent',
            'active-leaf',
        ]);
        expect(graph.edges.find((edge) => edge.target === 'inactive-goal')).toBeUndefined();
    });

    it('meets the 30px tree icons at their centres on phones too', () => {
        const graph = buildGraphPresentation({
            treeData: {
                id: 'root-1',
                name: 'Root Goal',
                type: 'UltimateGoal',
                children: [{ id: 'goal-1', name: 'Active Goal', type: 'LongTermGoal', children: [] }],
            },
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#FFD700',
            viewSettings: {},
            sessions: [],
            evidenceGoalIds: new Set(['goal-1']),
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: true,
        });

        const root = graph.nodes.find((node) => node.id === 'root-1');
        const edge = graph.edges.find((candidate) => candidate.id === 'root-1-goal-1');
        expect(edge?.data?.sourceCenter).toEqual({ x: root.position.x + 15, y: root.position.y + 15 });
    });

    it('highlights active lineage edges and adds a visible journey-to-root overlay', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'goal-1',
                    name: 'Active Goal',
                    type: 'LongTermGoal',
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
            sessions: [],
            evidenceGoalIds: new Set(['goal-1']),
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        const activeEdge = graph.edges.find((edge) => edge.id === 'root-1-goal-1');
        const activeOverlay = graph.edges.find((edge) => edge.id === 'root-1-goal-1-active-flow');
        const root = graph.nodes.find((node) => node.id === 'root-1');
        const child = graph.nodes.find((node) => node.id === 'goal-1');

        expect(activeEdge?.type).toBe('treeCenter');
        expect(activeEdge?.data?.sourceCenter).toEqual({
            x: root.position.x + 15,
            y: root.position.y + 15,
        });
        expect(activeEdge?.data?.targetCenter).toEqual({
            x: child.position.x + 15,
            y: child.position.y + 15,
        });
        expect(activeEdge?.className).toContain('active-branch-edge');
        expect(activeEdge?.style?.stroke).toBe('var(--color-active-branch-line, #60a5fa)');
        expect(activeEdge?.style?.strokeWidth).toBe(2.25);
        expect(activeEdge?.style?.opacity).toBe(0.88);
        expect(activeOverlay?.className).toContain('active-branch-flow-edge');
        expect(activeOverlay?.className).toContain('journey-edge-to-root');
        expect(activeOverlay?.style?.stroke).toBe('var(--color-active-branch-line, #60a5fa)');
        expect(activeOverlay?.style?.strokeDasharray).toBe('7 15');
        expect(activeOverlay?.style?.opacity).toBe(0.58);
    });

    it('does not derive active evidence locally when backend evidence is absent', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'goal-1',
                    name: 'Mapped Goal',
                    type: 'LongTermGoal',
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
            sessions: [
                {
                    activity_instances: [
                        {
                            completed: true,
                            activity_definition_id: 'activity-1',
                            time_stop: new Date().toISOString(),
                        },
                    ],
                },
            ],
            activities: [{ id: 'activity-1', associated_goal_ids: ['goal-1'] }],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        const edge = graph.edges.find((entry) => entry.id === 'root-1-goal-1');
        expect(edge?.className || '').not.toContain('active-branch-edge');
    });

    it('uses the completed color for active branches connecting two completed goals', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            completed: true,
            children: [
                {
                    id: 'goal-1',
                    name: 'Completed Active Goal',
                    type: 'LongTermGoal',
                    completed: true,
                    children: [],
                },
            ],
        };

        const graph = buildGraphPresentation({
            treeData,
            onNodeClick: () => {},
            onAddChild: () => {},
            selectedNodeId: null,
            completedGoalColor: '#facc15',
            viewSettings: {},
            sessions: [],
            evidenceGoalIds: new Set(['goal-1']),
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
        });

        const activeEdge = graph.edges.find((edge) => edge.id === 'root-1-goal-1');
        const activeOverlay = graph.edges.find((edge) => edge.id === 'root-1-goal-1-active-flow');

        expect(activeEdge?.className).toContain('completed-edge');
        expect(activeEdge?.className).toContain('active-branch-edge');
        expect(activeEdge?.style?.stroke).toBe('#facc15');
        expect(activeEdge?.style?.['--active-branch-highlight-color']).toBe('#facc15');
        expect(activeOverlay?.style?.stroke).toBe('#facc15');
        expect(activeOverlay?.style?.['--active-branch-highlight-color']).toBe('#facc15');
    });

    it('can arrange the same FlowTree nodes in hierarchy layout mode', () => {
        const treeData = {
            id: 'root-1',
            name: 'Root Goal',
            type: 'UltimateGoal',
            children: [
                {
                    id: 'parent-1',
                    name: 'Parent Goal',
                    type: 'LongTermGoal',
                    children: [
                        {
                            id: 'child-1',
                            name: 'Child Goal',
                            type: 'MidTermGoal',
                            children: [],
                        },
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
            sessions: [],
            activities: [],
            activityGroups: [],
            programs: [],
            isMobile: false,
            layoutMode: 'hierarchy',
        });

        const root = graph.nodes.find((node) => node.id === 'root-1');
        const parent = graph.nodes.find((node) => node.id === 'parent-1');
        const child = graph.nodes.find((node) => node.id === 'child-1');

        expect(parent.position.x).toBeGreaterThan(root.position.x);
        expect(child.position.x).toBeGreaterThan(parent.position.x);
        expect(parent.position.y).toBeGreaterThan(root.position.y);
        expect(child.position.y).toBeGreaterThan(parent.position.y);
        // React Flow's step geometry, drawn by flowTreeEdges.jsx so it can carry a time share.
        expect(graph.edges.every((edge) => edge.type === 'hierarchyStep')).toBe(true);
    });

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
