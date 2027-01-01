import { useMemo } from 'react';

import { resolveGoalLevel, useGoalLevels } from '../../contexts/GoalLevelsContext';
import { buildGraphPresentation, prepareGraphPresentation, getLayoutedElements, getHierarchyLayoutedElements, getRadialLayoutedElements } from './flowTreeGraphUtils';

/**
 * Lay out the goal tree for React Flow.
 *
 * The layout is expensive, so it recomputes only when its inputs change. Child
 * sorting resolves each node's level from the goal-levels data (stable across
 * renders) rather than the context's per-render helpers.
 */
export default function useFlowTreeGraph({
    treeData,
    onNodeClick,
    onAddChild,
    selectedNodeId,
    viewSettings,
    evidenceGoalIds,
    metricsSummary,
    activities,
    activityGroups,
    programs,
    allowedGoalIds,
    focusGoalIds = null,
    deleteWarningGoalIds = null,
    isMobile,
    layoutMode,
    activeGoalWindowDays = null,
    timeStats = null,
}) {
    const { getGoalColor, goalLevels } = useGoalLevels();
    const completedGoalColor = getGoalColor('Completed');
    const getSortChildrenBy = useMemo(
        () => (node) => resolveGoalLevel(goalLevels, node)?.sort_children_by,
        [goalLevels],
    );

    const graphViewSettings = useMemo(() => ({
        fadeInactiveBranches: Boolean(viewSettings?.fadeInactiveBranches),
        hideInactiveGoals: Boolean(viewSettings?.hideInactiveGoals),
        hideCompletedGoals: Boolean(viewSettings?.hideCompletedGoals),
        showTimeSplit: viewSettings?.showTimeSplit !== false,
        timeSplitAllTime: Boolean(viewSettings?.timeSplitAllTime),
        showEffortHeatmap: viewSettings?.showEffortHeatmap !== false,
    }), [
        viewSettings?.fadeInactiveBranches,
        viewSettings?.hideInactiveGoals,
        viewSettings?.hideCompletedGoals,
        viewSettings?.showTimeSplit,
        viewSettings?.timeSplitAllTime,
        viewSettings?.showEffortHeatmap,
    ]);

    const structure = useMemo(() => prepareGraphPresentation({
        treeData, onNodeClick, onAddChild, selectedNodeId, completedGoalColor, viewSettings: graphViewSettings,
        evidenceGoalIds, allowedGoalIds, focusGoalIds, deleteWarningGoalIds, getSortChildrenBy,
    }), [treeData, onNodeClick, onAddChild, selectedNodeId, completedGoalColor,
        graphViewSettings, evidenceGoalIds, allowedGoalIds, focusGoalIds, deleteWarningGoalIds, getSortChildrenBy]);

    // Fixed node dimensions make geometry depend only on ordered topology and layout.
    // Selection still changes topology when it narrows the tree to a lineage.
    const topology = JSON.stringify({
        nodes: structure?.rawNodes.map(({ id, data }) => ({ id, type: data?.type || null })) || [],
        edges: structure?.rawEdges.map(({ id, source, target }) => ({ id, source, target })) || [],
    });
    const geometry = useMemo(() => {
        const { nodes, edges } = JSON.parse(topology);
        if (layoutMode === 'hierarchy') return getHierarchyLayoutedElements(nodes, edges, isMobile);
        if (layoutMode === 'radial') return getRadialLayoutedElements(nodes, edges, isMobile);
        return getLayoutedElements(nodes, edges, isMobile);
    }, [topology, isMobile, layoutMode]);

    return useMemo(() => buildGraphPresentation({
        structure, geometry, completedGoalColor, metricsSummary, activities,
        activityGroups, programs, isMobile, layoutMode, activeGoalWindowDays, timeStats,
    }), [structure, geometry, completedGoalColor, metricsSummary, activities,
        activityGroups, programs, isMobile, layoutMode, activeGoalWindowDays, timeStats]);
}
