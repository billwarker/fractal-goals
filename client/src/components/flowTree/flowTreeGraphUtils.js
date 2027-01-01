import { getLayoutedElements, getHierarchyLayoutedElements, getRadialLayoutedElements } from './flowTreeLayout';
export { getLayoutedElements, getHierarchyLayoutedElements, getRadialLayoutedElements, FLOWTREE_LAYOUT_NODE_DIMENSIONS } from './flowTreeLayout';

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
import { buildSequenceEdges, getSequenceBadgeBox, getTreeIconCenter } from './flowTreeSequenceEdges';
import { getEffortHeatColor, siblingShares } from './flowTreeTimeStats';
import { orderSequencedSiblings } from '../../utils/goalSequenceOrder';

export { buildSequenceEdges, getSequenceBadgeBox, orderSequencedSiblings };

const toId = (value) => (value == null ? null : String(value));

export const DEFAULT_VIEW_SETTINGS = {
    fadeInactiveBranches: false,
    hideInactiveGoals: false,
    hideCompletedGoals: false,
    semanticZoom: true,
    hoverSpotlight: true,
    showLevelGuides: true,
    showTimeSplit: true,
    timeSplitAllTime: false,
    showEffortHeatmap: true,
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
    activeGoalWindowDays = null,
    getSortChildrenBy = null,
    structure = null,
    geometry = null,
    timeStats = null,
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
        : (layoutMode === 'radial'
            ? getRadialLayoutedElements(rawNodes, rawEdges, isMobile)
            : getLayoutedElements(rawNodes, rawEdges, isMobile)));
    const positions = new Map(layout.nodes.map((node) => [node.id, node.position]));
    const radialAlignById = new Map(layout.nodes.map((node) => [node.id, node.radialLabelAlign || null]));
    const radialDepthById = new Map(layout.nodes.map((node) => [node.id, node.radialDepth ?? null]));
    const levelDepthById = new Map(layout.nodes.map((node) => [node.id, node.levelDepth ?? null]));
    const radialPolarById = new Map(layout.nodes.map((node) => [node.id, node.radialPolar || null]));
    const edgeGeometry = new Map(layout.edges.map((edge) => [edge.id, edge]));
    const layoutedNodes = rawNodes.map((node) => ({
        ...node,
        position: positions.get(node.id),
        radialLabelAlign: radialAlignById.get(node.id) || null,
        radialDepth: radialDepthById.get(node.id),
        levelDepth: levelDepthById.get(node.id),
        radialPolar: radialPolarById.get(node.id) || null,
    }));
    const layoutedEdges = rawEdges.map((edge) => ({ ...edge, type: edgeGeometry.get(edge.id)?.type || edge.type,
        className: [edge.className, layoutMode === 'hierarchy' ? 'hierarchy-edge' : ''].filter(Boolean).join(' ') }));
    const layoutedNodeById = new Map(layoutedNodes.map((node) => [node.id, node]));

    // Each edge's share of its siblings' time, over every child so filters don't move the ratios.
    const timeShares = timeStats?.goals ? siblingShares(treeMaps.childrenById, timeStats.goals) : null;
    const goalName = (id) => getGoalNodeName(treeMaps.nodeById.get(id) || {});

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

    const hopDepthById = new Map();
    const computeHopDepth = (nodeId) => {
        if (hopDepthById.has(nodeId)) return hopDepthById.get(nodeId);
        const parentId = treeMaps.parentById.get(nodeId);
        const depth = parentId ? computeHopDepth(parentId) + 1 : 0;
        hopDepthById.set(nodeId, depth);
        return depth;
    };

    const nodes = layoutedNodes.map((node) => {
        const style = nodeStyleMap.get(node.id);
        const nodeDepth = layoutMode === 'radial'
            ? (node.radialDepth ?? computeHopDepth(node.id))
            : (node.levelDepth ?? computeHopDepth(node.id));
        const data = {
            ...node.data,
            layoutMode,
            radialLabelAlign: layoutMode === 'radial' ? (node.radialLabelAlign || 'right') : null,
            radialDepth: layoutMode === 'radial' ? (node.radialDepth ?? 0) : null,
            nodeDepth,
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

        const usesTreeCenterEdges = layoutMode !== 'hierarchy';
        const sourceCenter = layoutedNodeById.has(sourceId)
            ? getTreeIconCenter(layoutedNodeById.get(sourceId))
            : null;
        const targetCenter = layoutedNodeById.has(targetId)
            ? getTreeIconCenter(layoutedNodeById.get(targetId))
            : null;

        let radialCurve = null;
        if (layoutMode === 'radial' && sourceCenter && targetCenter) {
            const sourcePolar = layoutedNodeById.get(sourceId)?.radialPolar;
            const targetPolar = layoutedNodeById.get(targetId)?.radialPolar;
            if (sourcePolar && targetPolar) {
                if (sourcePolar.radius > 0) {
                    const rMid = (sourcePolar.radius + targetPolar.radius) / 2;
                    radialCurve = {
                        cp1x: rMid * Math.cos(sourcePolar.angle),
                        cp1y: rMid * Math.sin(sourcePolar.angle),
                        cp2x: rMid * Math.cos(targetPolar.angle),
                        cp2y: rMid * Math.sin(targetPolar.angle),
                    };
                } else if (targetPolar.radius > 0) {
                    // Gentle radial sweep from the root center that arrives straight along the target's spoke.
                    const swirlAngle = targetPolar.angle - 0.18;
                    const r1 = targetPolar.radius * 0.36;
                    const r2 = targetPolar.radius * 0.72;
                    radialCurve = {
                        cp1x: r1 * Math.cos(swirlAngle),
                        cp1y: r1 * Math.sin(swirlAngle),
                        cp2x: r2 * Math.cos(targetPolar.angle),
                        cp2y: r2 * Math.sin(targetPolar.angle),
                    };
                }
            }
        }

        const targetNodeData = layoutedNodeById.get(targetId)?.data;
        const sourceNodeData = layoutedNodeById.get(sourceId)?.data;
        const timeShare = timeShares?.[edge.id]
            ? {
                ...timeShares[edge.id],
                childName: goalName(targetId),
                parentName: goalName(sourceId),
                childGoal: targetNodeData ? {
                    goal: targetNodeData.goal || targetNodeData.type,
                    completed: Boolean(targetNodeData.completed),
                    isSmart: Boolean(targetNodeData.isSmart),
                } : null,
                parentGoal: sourceNodeData ? {
                    goal: sourceNodeData.goal || sourceNodeData.type,
                    completed: Boolean(sourceNodeData.completed),
                    isSmart: Boolean(sourceNodeData.isSmart),
                } : null,
                windowDays: timeStats.window_days ?? null,
            }
            : null;
        const isHeatmapActive = Boolean(normalizedSettings.showEffortHeatmap !== false && timeShare);
        if (isHeatmapActive && !shouldFadeEdge) {
            const shareVal = timeShare.share;
            const heatColor = getEffortHeatColor(shareVal);
            style.stroke = heatColor;
            style.opacity = shareVal != null && shareVal > 0 ? 0.92 : 0.42;
            style.strokeWidth = shareVal != null && shareVal >= 0.5 ? 2.25 : (shareVal != null && shareVal > 0 ? 1.85 : 1.3);
            style['--active-branch-highlight-color'] = heatColor;
        }

        const nextEdgeClassName = [
            nextClassName,
            isHeatmapActive && !shouldFadeEdge && timeShare.share != null && timeShare.share >= 0.45 ? 'effort-heatmap-hot' : '',
        ].filter(Boolean).join(' ');

        const effectiveTimeShare = normalizedSettings.showTimeSplit === false ? null : timeShare;
        const baseEdge = {
            ...edge,
            type: usesTreeCenterEdges ? 'treeCenter' : 'hierarchyStep',
            className: nextEdgeClassName,
            style,
            data: usesTreeCenterEdges
                ? {
                    ...(edge.data || {}),
                    timeShare: effectiveTimeShare,
                    sourceCenter,
                    targetCenter,
                    radialCurve,
                }
                : { ...(edge.data || {}), timeShare: effectiveTimeShare },
        };

        if (layoutMode === 'hierarchy' || !isActiveBranchEdge || shouldFadeEdge) {
            return [baseEdge];
        }

        const flowStrokeColor = isHeatmapActive ? style.stroke : activeBranchColor;
        return [
            baseEdge,
            {
                ...edge,
                id: `${edge.id}-active-flow`,
                type: 'treeCenter',
                className: 'active-branch-flow-edge journey-edge journey-edge-to-root',
                style: {
                    stroke: flowStrokeColor,
                    strokeWidth: 2,
                    strokeDasharray: '7 15',
                    opacity: 0.58,
                    pointerEvents: 'none',
                    '--active-branch-highlight-color': flowStrokeColor,
                },
                data: {
                    ...(edge.data || {}),
                    overlay: true,
                    sourceCenter,
                    targetCenter,
                    radialCurve,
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
        treeMaps.childrenById,
        activeGoalWindowDays
    );

    const sequenceArrows = layoutMode !== 'hierarchy' ? sequenceEdges.flatMap((edge) => {
        const source = layoutedNodeById.get(edge.source);
        const target = layoutedNodeById.get(edge.target);
        if (!source || !target) return [];
        const sourceWithData = { ...source, data: { ...source.data, radialLabelAlign: layoutMode === 'radial' ? (source.radialLabelAlign || 'right') : null } };
        const targetWithData = { ...target, data: { ...target.data, radialLabelAlign: layoutMode === 'radial' ? (target.radialLabelAlign || 'right') : null } };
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
                sourceBox: getSequenceBadgeBox(sourceWithData),
                targetBox: getSequenceBadgeBox(targetWithData),
                radialOrbitRadius: layoutMode === 'radial'
                    ? (source.radialPolar?.radius || target.radialPolar?.radius || null)
                    : null,
            },
        }];
    }) : [];

    return {
        nodes,
        edges: [...baseEdges, ...sequenceArrows],
        metrics,
        metricsContext: {
            rawNodes,
            visibleNodeIds,
            activeLineageIds,
            inactiveNodeIds,
            childrenById: treeMaps.childrenById,
            parentById: treeMaps.parentById,
            nodeById: treeMaps.nodeById,
        },
        radialRings: layoutMode === 'radial' ? (layout.radialRings || []) : [],
        levelGuides: layout.levelGuides || null,
    };
};
