import { getGoalNodeName } from '../../utils/goalNodeModel';
import { getTreeIconCenter } from './flowTreeSequenceEdges';
import { getEffortHeatColor } from './flowTreeTimeStats';

const toId = (value) => (value == null ? null : String(value));

export function buildFlowTreeEdges({
    layoutedEdges,
    layoutedNodeById,
    treeMaps,
    activeLineageIds,
    inactiveNodeIds,
    pausedNodeIds,
    normalizedSettings,
    completedGoalColor,
    layoutMode,
    timeShares,
    timeStats,
}) {
    const goalName = (id) => getGoalNodeName(treeMaps.nodeById.get(id) || {});

    return layoutedEdges.flatMap((edge) => {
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
            : 'var(--color-active-branch-line)';

        const shouldFadeEdge = !isDraftEdge && !isDeleteWarningEdge && normalizedSettings.fadeInactiveBranches
            && (pausedNodeIds.has(targetId) || inactiveNodeIds.has(targetId));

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
}
