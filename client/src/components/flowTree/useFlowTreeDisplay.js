import { useCallback, useEffect, useMemo, useRef, useState } from 'react';

import { buildGraphMetricsFromSummary, getActiveLineageIds } from '../../hooks/useFlowTreeMetrics';
import { deriveReplaySessionMetricsAt } from './flowTreeReplay';
import { getEffortHeatColor } from './flowTreeTimeStats';

export default function useFlowTreeDisplay({
    nodes,
    edges,
    graphMetrics,
    metricsContext,
    metricsSummary,
    activities,
    activityGroups,
    programs,
    activeGoalWindowDays,
    completedGoalColor,
    hoverSpotlightEnabled,
    externalHoveredNodeId = null,
    showMetricsOverlay,
    showTimeSplitEnabled,
    showEffortHeatmapEnabled,
    onMetricsScopeChange,
    replaySnapshot,
    replayCurrentTime,
    replayTimeShares,
}) {
    const [hoveredNodeId, setHoveredNodeId] = useState(null);
    const hoverLeaveTimerRef = useRef(null);

    useEffect(() => () => {
        if (hoverLeaveTimerRef.current) clearTimeout(hoverLeaveTimerRef.current);
    }, []);

    const effectiveHoveredNodeId = hoveredNodeId || (externalHoveredNodeId != null ? String(externalHoveredNodeId) : null);

    const { lineageSpotlightIds, hoveredSubtreeIds } = useMemo(() => {
        if (!hoverSpotlightEnabled || !effectiveHoveredNodeId) {
            return { lineageSpotlightIds: null, hoveredSubtreeIds: null };
        }
        if (!nodes.some((node) => node.id === effectiveHoveredNodeId)) {
            return { lineageSpotlightIds: null, hoveredSubtreeIds: null };
        }
        const parentById = new Map();
        const childrenById = new Map();
        edges.forEach((edge) => {
            if (edge.data?.overlay || edge.data?.sequence) return;
            parentById.set(edge.target, edge.source);
            if (!childrenById.has(edge.source)) childrenById.set(edge.source, []);
            childrenById.get(edge.source).push(edge.target);
        });

        const subtree = new Set([effectiveHoveredNodeId]);
        const queue = [effectiveHoveredNodeId];
        while (queue.length > 0) {
            const current = queue.shift();
            (childrenById.get(current) || []).forEach((childId) => {
                if (!subtree.has(childId)) {
                    subtree.add(childId);
                    queue.push(childId);
                }
            });
        }

        const spotlight = new Set(subtree);
        let cursor = parentById.get(effectiveHoveredNodeId);
        while (cursor && !spotlight.has(cursor)) {
            spotlight.add(cursor);
            cursor = parentById.get(cursor);
        }
        return { lineageSpotlightIds: spotlight, hoveredSubtreeIds: subtree };
    }, [edges, effectiveHoveredNodeId, hoverSpotlightEnabled, nodes]);

    useEffect(() => {
        if (!onMetricsScopeChange) return undefined;
        if (!showMetricsOverlay || !hoverSpotlightEnabled || !hoveredSubtreeIds) {
            onMetricsScopeChange(null);
            return undefined;
        }
        const ids = Array.from(hoveredSubtreeIds);
        const timer = setTimeout(() => {
            onMetricsScopeChange(ids);
        }, 120);
        return () => clearTimeout(timer);
    }, [hoverSpotlightEnabled, hoveredSubtreeIds, onMetricsScopeChange, showMetricsOverlay]);

    const displayedMetrics = useMemo(() => {
        if (!showMetricsOverlay) return null;
        if (replaySnapshot && metricsContext && replayCurrentTime != null) {
            const replayRawNodes = metricsContext.rawNodes
                .filter((node) => replaySnapshot.visibleIds.has(node.id))
                .map((node) => ({
                    ...node,
                    data: { ...node.data, completed: replaySnapshot.completedIds.has(node.id) },
                }));
            const replaySessionMetrics = deriveReplaySessionMetricsAt(
                metricsSummary,
                replayCurrentTime,
                activeGoalWindowDays
            );
            const effectiveSummary = replaySessionMetrics ? replaySessionMetrics.summary : metricsSummary;
            const effectiveActiveLineageIds = replaySessionMetrics
                ? getActiveLineageIds(
                    replaySessionMetrics.recentEvidenceGoalIds,
                    metricsContext.parentById,
                    metricsContext.nodeById
                )
                : metricsContext.activeLineageIds;
            return buildGraphMetricsFromSummary(
                replayRawNodes,
                replaySnapshot.visibleIds,
                effectiveActiveLineageIds,
                metricsContext.inactiveNodeIds,
                activities,
                activityGroups,
                programs,
                effectiveSummary,
                metricsContext.childrenById,
                activeGoalWindowDays,
                replayCurrentTime
            );
        }
        if (!hoveredSubtreeIds || !metricsContext) return graphMetrics;
        return buildGraphMetricsFromSummary(
            metricsContext.rawNodes,
            hoveredSubtreeIds,
            metricsContext.activeLineageIds,
            metricsContext.inactiveNodeIds,
            activities,
            activityGroups,
            programs,
            metricsSummary,
            metricsContext.childrenById,
            activeGoalWindowDays
        );
    }, [
        activeGoalWindowDays,
        activities,
        activityGroups,
        graphMetrics,
        hoveredSubtreeIds,
        metricsContext,
        metricsSummary,
        programs,
        replayCurrentTime,
        replaySnapshot,
        showMetricsOverlay,
    ]);

    const displayNodes = useMemo(() => nodes.map((node) => {
        const classes = [node.className];
        let nextData = node.data;

        if (replaySnapshot) {
            const isVis = replaySnapshot.visibleIds.has(node.id);
            const isComp = replaySnapshot.completedIds.has(node.id);
            classes.push(isVis ? 'flowtree-replay-visible' : 'flowtree-replay-hidden');
            if (replaySnapshot.sproutedIds.has(node.id)) classes.push('flowtree-replay-sprout');
            if (replaySnapshot.ignitedIds.has(node.id)) classes.push('flowtree-replay-complete');
            if (Boolean(node.data?.completed) !== isComp) {
                nextData = { ...node.data, completed: isComp };
            }
        } else if (lineageSpotlightIds) {
            const isSpotlight = lineageSpotlightIds.has(node.id);
            const isHovered = node.id === effectiveHoveredNodeId;
            classes.push(isSpotlight
                ? (isHovered ? 'flowtree-spotlight-hovered' : 'flowtree-spotlight-active')
                : 'flowtree-spotlight-dimmed');
        }

        const className = classes.filter(Boolean).join(' ');
        if (nextData === node.data && className === (node.className || '')) return node;
        return { ...node, data: nextData, className };
    }), [effectiveHoveredNodeId, lineageSpotlightIds, nodes, replaySnapshot]);

    const displayEdges = useMemo(() => edges.map((edge) => {
        const classes = [edge.className];
        let nextStyle = edge.style;
        let nextData = edge.data;

        if (replaySnapshot) {
            if (edge.data?.overlay) {
                classes.push('flowtree-replay-hidden');
            } else {
                const isVis = replaySnapshot.visibleIds.has(edge.source)
                    && replaySnapshot.visibleIds.has(edge.target);
                classes.push(isVis ? 'flowtree-replay-visible' : 'flowtree-replay-hidden');
                if (!isVis) {
                    if (edge.data?.timeShare) nextData = { ...edge.data, timeShare: null };
                } else if (!edge.data?.sequence) {
                    const targetComp = replaySnapshot.completedIds.has(edge.target);
                    const replayShareEntry = replayTimeShares?.shares?.[edge.id] || null;
                    if (showEffortHeatmapEnabled && replayShareEntry) {
                        const shareVal = replayShareEntry.share;
                        const heatColor = getEffortHeatColor(shareVal);
                        nextStyle = {
                            ...(edge.style || {}),
                            stroke: heatColor,
                            opacity: shareVal != null && shareVal > 0 ? 0.92 : 0.42,
                            strokeWidth: shareVal != null && shareVal >= 0.5 ? 2.25 : (shareVal != null && shareVal > 0 ? 1.85 : 1.3),
                            '--active-branch-highlight-color': heatColor,
                        };
                        if (shareVal != null && shareVal >= 0.45) classes.push('effort-heatmap-hot');
                    } else {
                        nextStyle = {
                            ...(edge.style || {}),
                            stroke: targetComp ? completedGoalColor : 'var(--color-connection-line)',
                            strokeWidth: targetComp ? 2.5 : 1.5,
                        };
                    }
                    if (edge.data?.timeShare) {
                        nextData = {
                            ...edge.data,
                            timeShare: showTimeSplitEnabled && replayShareEntry
                                ? { ...edge.data.timeShare, ...replayShareEntry, windowDays: replayTimeShares.windowDays }
                                : null,
                        };
                    }
                }
            }
        } else if (lineageSpotlightIds) {
            const isSpotlight = lineageSpotlightIds.has(edge.source) && lineageSpotlightIds.has(edge.target);
            classes.push(isSpotlight ? 'flowtree-spotlight-edge-active' : 'flowtree-spotlight-edge-dimmed');
        }

        const className = classes.filter(Boolean).join(' ');
        if (nextStyle === edge.style && nextData === edge.data && className === (edge.className || '')) return edge;
        return { ...edge, style: nextStyle, data: nextData, className };
    }), [
        completedGoalColor,
        edges,
        lineageSpotlightIds,
        replaySnapshot,
        replayTimeShares,
        showEffortHeatmapEnabled,
        showTimeSplitEnabled,
    ]);

    const handleNodeMouseEnter = useCallback((_, node) => {
        if (hoverLeaveTimerRef.current) {
            clearTimeout(hoverLeaveTimerRef.current);
            hoverLeaveTimerRef.current = null;
        }
        if (hoverSpotlightEnabled && node?.id) {
            setHoveredNodeId(node.id);
        }
    }, [hoverSpotlightEnabled]);

    const handleNodeMouseLeave = useCallback(() => {
        if (!hoverSpotlightEnabled) return;
        if (hoverLeaveTimerRef.current) clearTimeout(hoverLeaveTimerRef.current);
        hoverLeaveTimerRef.current = setTimeout(() => {
            hoverLeaveTimerRef.current = null;
            setHoveredNodeId(null);
        }, 65);
    }, [hoverSpotlightEnabled]);

    return {
        displayedMetrics,
        displayNodes,
        displayEdges,
        handleNodeMouseEnter,
        handleNodeMouseLeave,
    };
}
