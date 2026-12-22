import { getLayoutedElements, getHierarchyLayoutedElements } from './flowTreeLayout';
export { getLayoutedElements, getHierarchyLayoutedElements, FLOWTREE_LAYOUT_NODE_DIMENSIONS } from './flowTreeLayout';

import { buildGraphMetricsFromSummary, getActiveLineageIds, getInactiveNodeIds } from '../../hooks/useFlowTreeMetrics';
import { getValidChildTypes } from '../../utils/goalHelpers';
import {
    getGoalNodeChildren,
    getGoalNodeId,
    getGoalNodeName,
    getGoalNodeType,
    normalizeGoalNode,
} from '../../utils/goalNodeModel';
import { isSMART } from '../../utils/smartHelpers';
import { buildTreeMaps, getLineagePath, sortChildren } from './flowTreeTreeUtils';
import { orderSequencedSiblings } from '../../utils/goalSequenceOrder';

export { orderSequencedSiblings };

const toId = (value) => (value == null ? null : String(value));

// FlowTreeNode draws tree-layout icons at 30px on every viewport, so edges meet at the corner plus 15.
const TREE_ICON_SIZE = 30;
const getTreeIconCenter = (node) => ({
    x: node.position.x + (TREE_ICON_SIZE / 2),
    y: node.position.y + (TREE_ICON_SIZE / 2),
});

// Mirrors .sequenceStepNumber in FlowTree.module.css: 16px tall, at least 16px wide, 6px left of the icon.
const SEQUENCE_BADGE_GAP = 6;
const SEQUENCE_BADGE_HEIGHT = 16;
// Tree-layout icons are 30px on every viewport, so the badge centre doesn't depend on isMobile.
export const getSequenceBadgeBox = (node) => {
    const label = String(node.data?.sequencePosition ?? '');
    const width = Math.max(SEQUENCE_BADGE_HEIGHT, 8 + (label.length * 6));
    return {
        x: node.position.x - SEQUENCE_BADGE_GAP - (width / 2),
        y: getTreeIconCenter(node).y,
        halfWidth: width / 2,
        halfHeight: SEQUENCE_BADGE_HEIGHT / 2,
    };
};

/** Dashed arrows between consecutive visible steps of each sequence (not used for layout). */
export const buildSequenceEdges = (orderedChildren, visibleNodeIds) => {
    const byTrack = new Map();
    orderedChildren.forEach((child) => {
        const trackId = toId(child.sequence_track_id ?? child.attributes?.sequence_track_id);
        const childId = toId(getGoalNodeId(child));
        if (trackId && childId && visibleNodeIds.has(childId)) byTrack.set(trackId, [...(byTrack.get(trackId) || []), child]);
    });
    return [...byTrack.values()].flatMap((steps) => steps.slice(1).map((step, index) => {
        const source = toId(getGoalNodeId(steps[index]));
        const target = toId(getGoalNodeId(step));
        return {
            id: `sequence-${source}-${target}`,
            source,
            target,
            type: 'sequence',
            className: 'sequence-edge',
            data: { sequence: true },
        };
    }));
};

export const DEFAULT_VIEW_SETTINGS = {
    fadeInactiveBranches: false,
    hideInactiveGoals: false,
    hideCompletedGoals: false,
};

export const convertTreeToFlow = (
    treeData,
    onNodeClick,
    onAddChild,
    selectedNodeId = null,
    completedGoalColor = '#FFD700',
    {
        hideCompletedGoals = false,
        hiddenInactiveGoalIds = null,
        activeLineageIds = new Set(),
        allowedGoalIds = null,
        focusGoalIds = null,
        deleteWarningGoalIds = null,
        getSortChildrenBy = null,
    } = {}
) => {
    const nodes = [];
    const edges = [];
    const siblingGroups = [];
    const addedNodeIds = new Set();
    const visibleNodeIds = new Set();

    // A host-supplied focus (e.g. sequencing) replaces the selected goal's lineage.
    const lineagePath = focusGoalIds || (selectedNodeId ? getLineagePath(treeData, selectedNodeId) : null);

    const traverse = (node, parentId = null) => {
        if (!node) return;

        const normalizedNode = normalizeGoalNode(node);
        const nodeId = toId(getGoalNodeId(normalizedNode));
        if (!nodeId) return;
        const isDraft = Boolean(node.isDraft || node.attributes?.isDraft);

        if (addedNodeIds.has(nodeId)) return;
        if (!isDraft && allowedGoalIds && !allowedGoalIds.has(nodeId)) return;
        if (lineagePath && !lineagePath.has(nodeId)) return;
        if (!isDraft && hideCompletedGoals && Boolean(node.attributes?.completed || node.completed)) return;
        if (!isDraft && hiddenInactiveGoalIds?.has(nodeId) && !activeLineageIds.has(nodeId)) return;

        const nodeType = getGoalNodeType(normalizedNode);

        addedNodeIds.add(nodeId);
        visibleNodeIds.add(nodeId);

        const isPendingDelete = Boolean(deleteWarningGoalIds?.has(nodeId));
        if (parentId) {
            const isCompleted = Boolean(node.attributes?.completed || node.completed);
            edges.push({
                id: `${parentId}-${nodeId}`,
                source: toId(parentId),
                target: nodeId,
                type: 'straight',
                className: isPendingDelete ? 'delete-warning-edge' : (isDraft ? 'draft-edge' : (isCompleted ? 'completed-edge' : '')),
                data: isPendingDelete ? { isPendingDelete: true } : (isDraft ? { isDraft: true } : undefined),
                style: {
                    stroke: isPendingDelete ? 'var(--color-brand-danger)' : (isCompleted ? completedGoalColor : 'var(--color-connection-line)'),
                    strokeWidth: isPendingDelete ? 2.2 : (isCompleted ? 2.5 : 1.5),
                },
            });
        }

        const validChildren = getValidChildTypes(nodeType);
        const hasAddChild = !isDraft && Boolean(onAddChild) && validChildren.length > 0;
        const childTypeName = hasAddChild
            ? (validChildren.length === 1 ? validChildren[0].replace(/([A-Z])/g, ' $1').trim() : 'Child Goal')
            : null;

        nodes.push({
            id: nodeId,
            type: 'custom',
            position: { x: 0, y: 0 },
            data: {
                goal: normalizedNode,
                label: getGoalNodeName(normalizedNode),
                type: nodeType,
                completed: normalizedNode.completed,
                completed_at: normalizedNode.completed_at,
                paused: normalizedNode.paused,
                sequencePosition: normalizedNode.sequence_track_id ? (normalizedNode.sequence_position ?? null) : null,
                created_at: normalizedNode.created_at,
                deadline: normalizedNode.deadline,
                hasChildren: normalizedNode.children.length > 0,
                isSmart: normalizedNode.is_smart || isSMART(node),
                isDraft,
                isPendingDelete,
                layoutMode: 'tree',
                onClick: !isDraft && onNodeClick ? () => onNodeClick(node) : undefined,
                onAddChild: hasAddChild ? () => onAddChild(node) : null,
                childTypeName,
            },
        });

        const children = getGoalNodeChildren(node);
        if (children.length > 0) {
            // Landing snapshots embed level settings; app goals resolve them by level_id.
            const sortBy = node.level_characteristics?.sort_children_by
                || node.attributes?.level_characteristics?.sort_children_by
                || getSortChildrenBy?.(node);
            const sortedChildren = orderSequencedSiblings(sortChildren(children, sortBy));
            siblingGroups.push(sortedChildren);
            sortedChildren.forEach((child) => traverse(child, nodeId));
        }
    };

    traverse(treeData);
    const sequenceEdges = siblingGroups.flatMap((group) => buildSequenceEdges(group, visibleNodeIds));

    return { nodes, edges, visibleNodeIds, sequenceEdges };
};

export const prepareGraphPresentation = ({
    treeData,
    onNodeClick,
    onAddChild,
    selectedNodeId,
    completedGoalColor,
    viewSettings,
    evidenceGoalIds,
    allowedGoalIds = null,
    focusGoalIds = null,
    deleteWarningGoalIds = null,
    getSortChildrenBy = null,
}) => {
    if (!treeData) {
        return null;
    }

    const normalizedSettings = {
        ...DEFAULT_VIEW_SETTINGS,
        ...(viewSettings || {}),
    };

    const treeMaps = buildTreeMaps(treeData);
    const effectiveEvidenceGoalIds = evidenceGoalIds || new Set();
    const activeLineageIds = getActiveLineageIds(effectiveEvidenceGoalIds, treeMaps.parentById, treeMaps.nodeById);
    const inactiveNodeIds = getInactiveNodeIds(treeMaps.nodeById, treeMaps.childrenById, effectiveEvidenceGoalIds);

    const { nodes: rawNodes, edges: rawEdges, visibleNodeIds, sequenceEdges } = convertTreeToFlow(
        treeData,
        onNodeClick,
        onAddChild,
        selectedNodeId,
        completedGoalColor,
        {
            hideCompletedGoals: normalizedSettings.hideCompletedGoals,
            hiddenInactiveGoalIds: normalizedSettings.hideInactiveGoals ? inactiveNodeIds : null,
            activeLineageIds,
            allowedGoalIds,
            focusGoalIds,
            deleteWarningGoalIds,
            getSortChildrenBy,
        }
    );

    // Sequence arrows are drawn over the tree but never fed to layout, so positions don't change.
    return { rawNodes, rawEdges, visibleNodeIds, treeMaps, effectiveEvidenceGoalIds,
        activeLineageIds, inactiveNodeIds, normalizedSettings, sequenceEdges };
};

export const buildGraphPresentation = ({
    treeData,
    onNodeClick,
    onAddChild,
    selectedNodeId,
    completedGoalColor,
    viewSettings,
    evidenceGoalIds,
    metricsSummary,
    activities,
    activityGroups,
    programs,
    allowedGoalIds = null,
    focusGoalIds = null,
    deleteWarningGoalIds = null,
    isMobile,
    layoutMode = 'tree',
    getSortChildrenBy = null,
    structure = null,
    geometry = null,
}) => {
    const prepared = structure || prepareGraphPresentation({
        treeData, onNodeClick, onAddChild, selectedNodeId, completedGoalColor, viewSettings,
        evidenceGoalIds, allowedGoalIds, focusGoalIds, deleteWarningGoalIds, getSortChildrenBy,
    });
    if (!prepared) return { nodes: [], edges: [], metrics: null };
    const { rawNodes, rawEdges, visibleNodeIds, treeMaps, effectiveEvidenceGoalIds,
        activeLineageIds, inactiveNodeIds, normalizedSettings, sequenceEdges = [] } = prepared;

    const layout = geometry || (layoutMode === 'hierarchy'
        ? getHierarchyLayoutedElements(rawNodes, rawEdges, isMobile)
        : getLayoutedElements(rawNodes, rawEdges, 'TB', isMobile));
    const positions = new Map(layout.nodes.map((node) => [node.id, node.position]));
    const edgeGeometry = new Map(layout.edges.map((edge) => [edge.id, edge]));
    const layoutedNodes = rawNodes.map((node) => ({ ...node, position: positions.get(node.id) }));
    const layoutedEdges = rawEdges.map((edge) => ({ ...edge, type: edgeGeometry.get(edge.id)?.type || edge.type,
        className: [edge.className, layoutMode === 'hierarchy' ? 'hierarchy-edge' : ''].filter(Boolean).join(' ') }));
    const layoutedNodeById = new Map(layoutedNodes.map((node) => [node.id, node]));

    const nodeStyleMap = new Map();
    const pausedNodeIds = new Set();
    layoutedNodes.forEach((node) => {
        if (node.data?.isDraft) {
            nodeStyleMap.set(node.id, {
                opacity: 0.52,
                pointerEvents: 'none',
                transition: 'opacity 220ms ease-in-out',
            });
            return;
        }
        const isActive = activeLineageIds.has(node.id);
        const isInactive = inactiveNodeIds.has(node.id);
        const isPaused = Boolean(node.data?.paused);
        const shouldFadeInactive = isInactive && !isActive;
        const shouldFade = normalizedSettings.fadeInactiveBranches && (shouldFadeInactive || isPaused);

        if (isPaused) {
            pausedNodeIds.add(node.id);
        }

        if (shouldFade) {
            nodeStyleMap.set(node.id, {
                opacity: isPaused ? 0.34 : 0.22,
                transition: 'opacity 140ms ease-in-out',
            });
        }
    });

    const nodes = layoutedNodes.map((node) => {
        const style = nodeStyleMap.get(node.id);
        const data = {
            ...node.data,
            layoutMode,
            hasEvidence: effectiveEvidenceGoalIds.has(node.id),
        };
        if (!style) return { ...node, data };
        return { ...node, data, style };
    });

    const baseEdges = layoutedEdges.flatMap((edge) => {
        const sourceId = toId(edge.source);
        const targetId = toId(edge.target);
        const isDraftEdge = Boolean(edge.data?.isDraft);
        const isDeleteWarningEdge = Boolean(edge.data?.isPendingDelete);
        const isActiveBranchEdge = !isDraftEdge && !isDeleteWarningEdge && activeLineageIds.has(sourceId) && activeLineageIds.has(targetId);
        const sourceNode = treeMaps.nodeById.get(sourceId);
        const targetNode = treeMaps.nodeById.get(targetId);
        const sourceCompleted = Boolean(sourceNode?.attributes?.completed || sourceNode?.completed);
        const targetCompleted = Boolean(targetNode?.attributes?.completed || targetNode?.completed);
        const connectsCompletedGoals = sourceCompleted && targetCompleted;
        const activeBranchColor = connectsCompletedGoals
            ? completedGoalColor
            : 'var(--color-active-branch-line, #60a5fa)';

        const shouldFadeEdge = !isDraftEdge && !isDeleteWarningEdge && normalizedSettings.fadeInactiveBranches
            && (
                pausedNodeIds.has(targetId)
                || inactiveNodeIds.has(targetId)
            );

        const nextClassName = [
            edge.className,
            isActiveBranchEdge && !shouldFadeEdge ? 'active-branch-edge' : '',
            shouldFadeEdge ? 'faded-edge' : '',
        ].filter(Boolean).join(' ');

        const style = { ...(edge.style || {}) };
        if (isDraftEdge) {
            style.opacity = 0.52;
            style.strokeDasharray = '6 4';
            style.transition = 'opacity 220ms ease-in-out';
        }
        if (isDeleteWarningEdge) {
            Object.assign(style, { stroke: 'var(--color-brand-danger)', strokeWidth: 2.25, opacity: 0.92 });
        }
        if (isActiveBranchEdge && !shouldFadeEdge) {
            style.stroke = activeBranchColor;
            style.strokeWidth = edge.className?.includes('completed-edge') ? 3 : 2.25;
            style.opacity = 0.88;
            style['--active-branch-highlight-color'] = activeBranchColor;
        }
        if (shouldFadeEdge) {
            style.opacity = pausedNodeIds.has(targetId) ? 0.26 : 0.16;
            style.strokeWidth = 1;
        }

        const baseEdge = {
            ...edge,
            type: layoutMode === 'tree' ? 'treeCenter' : edge.type,
            className: nextClassName,
            style,
            data: layoutMode === 'tree'
                ? {
                    ...(edge.data || {}),
                    sourceCenter: layoutedNodeById.has(sourceId)
                        ? getTreeIconCenter(layoutedNodeById.get(sourceId))
                        : null,
                    targetCenter: layoutedNodeById.has(targetId)
                        ? getTreeIconCenter(layoutedNodeById.get(targetId))
                        : null,
                }
                : edge.data,
        };

        if (layoutMode === 'hierarchy' || !isActiveBranchEdge || shouldFadeEdge) {
            return [baseEdge];
        }

        return [
            baseEdge,
            {
                ...edge,
                id: `${edge.id}-active-flow`,
                type: 'treeCenter',
                className: 'active-branch-flow-edge journey-edge journey-edge-to-root',
                style: {
                    stroke: activeBranchColor,
                    strokeWidth: 2,
                    strokeDasharray: '7 15',
                    opacity: 0.58,
                    pointerEvents: 'none',
                    '--active-branch-highlight-color': activeBranchColor,
                },
                data: {
                    ...(edge.data || {}),
                    overlay: true,
                    sourceCenter: layoutedNodeById.has(sourceId)
                        ? getTreeIconCenter(layoutedNodeById.get(sourceId))
                        : null,
                    targetCenter: layoutedNodeById.has(targetId)
                        ? getTreeIconCenter(layoutedNodeById.get(targetId))
                        : null,
                },
            },
        ];
    });

    const metrics = buildGraphMetricsFromSummary(
        rawNodes,
        visibleNodeIds,
        activeLineageIds,
        inactiveNodeIds,
        activities,
        activityGroups,
        programs || [],
        metricsSummary,
        treeMaps.childrenById
    );

    const sequenceArrows = layoutMode === 'tree' ? sequenceEdges.flatMap((edge) => {
        const source = layoutedNodeById.get(edge.source);
        const target = layoutedNodeById.get(edge.target);
        if (!source || !target) return [];
        const touchesDraft = Boolean(source.data?.isDraft || target.data?.isDraft);
        return [{
            ...edge,
            // zIndex 0 keeps the arrow in the edge layer, beneath goal names and metadata.
            zIndex: 0,
            style: {
                stroke: 'var(--color-text-muted)',
                strokeWidth: 1.5,
                strokeDasharray: '5 5',
                pointerEvents: 'none',
                ...(touchesDraft ? { opacity: 0.6 } : {}),
            },
            markerEnd: { type: 'arrowclosed', color: 'var(--color-text-muted)', width: 14, height: 14 },
            data: {
                ...edge.data,
                sourceBox: getSequenceBadgeBox(source),
                targetBox: getSequenceBadgeBox(target),
            },
        }];
    }) : [];

    return {
        nodes,
        edges: [...baseEdges, ...sequenceArrows],
        metrics,
    };
};
