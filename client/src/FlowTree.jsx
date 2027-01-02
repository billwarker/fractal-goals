import React, { useEffect } from 'react';
import ReactFlow, { useEdgesState, useNodesState } from 'reactflow';

import { DEFAULT_VIEW_SETTINGS } from './components/flowTree/flowTreeGraphUtils';
import FlowTreeMetricsOverlay from './components/flowTree/FlowTreeMetricsOverlay';
import FlowTreeNode from './components/flowTree/FlowTreeNode';
import FlowTreeReplayBar from './components/flowTree/FlowTreeReplayBar';
import LevelGuidesOverlay from './components/flowTree/LevelGuidesOverlay';
import { FlowTreeEdgeStatsContext, flowTreeEdgeTypes as edgeTypes } from './components/flowTree/flowTreeEdges';
import FlowTreeEdgeStats from './components/flowTree/FlowTreeEdgeStats';
import useFlowTreeDisplay from './components/flowTree/useFlowTreeDisplay';
import useFlowTreeEdgeStats from './components/flowTree/useFlowTreeEdgeStats';
import useFlowTreeGraph from './components/flowTree/useFlowTreeGraph';
import useFlowTreeReplay from './components/flowTree/useFlowTreeReplay';
import useFlowTreeViewport from './components/flowTree/useFlowTreeViewport';
import { ACTIVE_GOAL_WINDOW_DAYS } from './hooks/useFlowTreeMetrics';
import useIsMobile from './hooks/useIsMobile';
import { useGoalLevels } from './contexts/GoalLevelsContext';
import EmptyState from './components/common/EmptyState';
import './FlowTree.css';
import 'reactflow/dist/style.css';
import styles from './FlowTree.module.css';

const nodeTypes = {
    custom: FlowTreeNode,
};

const EMPTY_ARRAY = [];

const getFlowZoomBucket = (zoom) => {
    if (zoom < 0.36) return 'overview';
    if (zoom < 0.62) return 'mid';
    return 'detail';
};

const FlowTree = React.forwardRef(({
    treeData,
    evidenceGoalIds = null,
    metricsSummary = null,
    activities = EMPTY_ARRAY,
    activityGroups = EMPTY_ARRAY,
    programs = EMPTY_ARRAY,
    allowedGoalIds = null,
    focusGoalIds = null,
    deleteWarningGoalIds = null,
    scopedProgramName = null,
    viewSettings = DEFAULT_VIEW_SETTINGS,
    onNodeClick,
    onAddChild,
    sidebarOpen,
    selectedNodeId,
    zoomTargetNodeId = null,
    activeGoalWindowDays = ACTIVE_GOAL_WINDOW_DAYS,
    scopeTransitionKey = 0,
    layoutMode = 'tree',
    interactionLocked = false,
    onMetricsScopeChange = null,
    isReplayActive = false,
    onExitReplay = null,
    timeStats = null,
    externalHoveredNodeId = null,
}, ref) => {
    const { getGoalColor } = useGoalLevels();
    const completedGoalColor = getGoalColor('Completed') || 'var(--color-brand-warning)';
    const flowTreeContainerRef = React.useRef(null);
    const isMobile = useIsMobile();

    const {
        nodes: graphNodes,
        edges: graphEdges,
        metrics: graphMetrics,
        metricsContext = null,
        levelGuides = null,
    } = useFlowTreeGraph({
        treeData, onNodeClick, onAddChild, selectedNodeId, viewSettings, evidenceGoalIds,
        metricsSummary, activities, activityGroups, programs, allowedGoalIds, focusGoalIds,
        deleteWarningGoalIds, isMobile, layoutMode, activeGoalWindowDays,
        timeStats: (viewSettings.showTimeSplit === false && viewSettings.showEffortHeatmap === false) ? null : timeStats,
    });
    const [nodes, setNodes, onNodesChange] = useNodesState(graphNodes);
    const [edges, setEdges, onEdgesChange] = useEdgesState(graphEdges);

    useEffect(() => {
        setNodes(graphNodes);
        setEdges(graphEdges);
    }, [graphNodes, graphEdges, setNodes, setEdges]);

    const {
        isVisible,
        flowViewport,
        handleReactFlowInit,
        handleMove,
        startFadeOut,
    } = useFlowTreeViewport({
        nodes,
        graphNodes,
        isMobile,
        layoutMode,
        sidebarOpen,
        selectedNodeId,
        zoomTargetNodeId,
        scopeTransitionKey,
        flowTreeContainerRef,
    });

    React.useImperativeHandle(ref, () => ({ startFadeOut }), [startFadeOut]);

    const edgeStats = useFlowTreeEdgeStats(edges);
    const showEmptyScopedProgramMessage = Boolean(scopedProgramName) && nodes.length === 0;
    const showNoActiveGoalsMessage = !showEmptyScopedProgramMessage
        && Boolean(viewSettings?.hideInactiveGoals)
        && nodes.length === 0;
    const emptyState = showEmptyScopedProgramMessage
        ? { title: `No visible goals in ${scopedProgramName}`, description: 'Show inactive or completed goals, or associate goals with this program.' }
        : (showNoActiveGoalsMessage
            ? { title: 'No active goals in this view', description: 'Show inactive goals or add a smaller goal beneath your ultimate goal to keep building the tree.' }
            : null);

    const semanticZoomEnabled = viewSettings?.semanticZoom !== false;
    const hoverSpotlightEnabled = viewSettings?.hoverSpotlight !== false;
    const showLevelGuidesEnabled = viewSettings?.showLevelGuides !== false;
    const showMetricsOverlay = Boolean(viewSettings?.showMetricsOverlay);
    const showTimeSplitEnabled = viewSettings?.showTimeSplit !== false;
    const showEffortHeatmapEnabled = viewSettings?.showEffortHeatmap !== false;
    const timeSplitAllTime = Boolean(viewSettings?.timeSplitAllTime);

    const {
        replayState,
        replayTimeline,
        replayCurrentTime,
        replaySnapshot,
        replayTimeShares,
        handleReplayTogglePlay,
        handleReplayRestart,
        handleReplayScrub,
        handleReplayCycleSpeed,
        handleReplayTogglePacing,
    } = useFlowTreeReplay({
        isReplayActive,
        onExitReplay,
        nodes,
        edges,
        metricsContext,
        metricsSummary,
        activeGoalWindowDays,
        showTimeSplitEnabled,
        showEffortHeatmapEnabled,
        timeSplitAllTime,
    });

    const {
        displayedMetrics,
        displayNodes,
        displayEdges,
        handleNodeMouseEnter,
        handleNodeMouseLeave,
    } = useFlowTreeDisplay({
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
        externalHoveredNodeId,
        showMetricsOverlay,
        showTimeSplitEnabled,
        showEffortHeatmapEnabled,
        onMetricsScopeChange,
        replaySnapshot,
        replayCurrentTime,
        replayTimeShares,
    });

    const flowZoomBucket = semanticZoomEnabled ? getFlowZoomBucket(flowViewport.zoom) : undefined;

    return (
        <div
            ref={flowTreeContainerRef}
            className={`${styles.flowTreeContainer} ${isVisible ? styles.flowTreeVisible : styles.flowTreeHidden}`}
            data-layout-mode={layoutMode}
            data-flow-zoom={flowZoomBucket}
        >
            {showLevelGuidesEnabled && levelGuides && (
                <LevelGuidesOverlay guides={levelGuides} viewport={flowViewport} />
            )}
            <FlowTreeEdgeStatsContext.Provider value={edgeStats.context}>
                <ReactFlow
                    nodes={displayNodes}
                    edges={displayEdges}
                    {...edgeStats.handlers}
                    onNodesChange={onNodesChange}
                    onEdgesChange={onEdgesChange}
                    onMove={handleMove}
                    onNodeMouseEnter={handleNodeMouseEnter}
                    onNodeMouseLeave={handleNodeMouseLeave}
                    nodeTypes={nodeTypes}
                    edgeTypes={edgeTypes}
                    onInit={handleReactFlowInit}
                    fitView
                    fitViewOptions={{ padding: isMobile ? 0.08 : 0.2 }}
                    attributionPosition="bottom-left"
                    minZoom={isMobile ? 0.06 : 0.1}
                    maxZoom={isMobile ? 1.6 : 2}
                    nodesConnectable={false}
                    edgesFocusable={false}
                    nodesDraggable={false}
                    panOnScroll={!interactionLocked && isMobile}
                    zoomOnScroll={!interactionLocked}
                    panOnDrag={interactionLocked ? false : (layoutMode === 'hierarchy' ? true : (isMobile ? true : [0]))}
                    defaultEdgeOptions={{
                        type: 'straight',
                        style: { stroke: 'var(--color-connection-line)', strokeWidth: 1.5 }
                    }}
                    proOptions={{ hideAttribution: true }}
                />
            </FlowTreeEdgeStatsContext.Provider>

            <FlowTreeEdgeStats {...edgeStats.card} />

            {emptyState && (
                <EmptyState
                    className={styles.emptyState}
                    title={emptyState.title}
                    description={emptyState.description}
                />
            )}

            {viewSettings.showMetricsOverlay && (
                <FlowTreeMetricsOverlay displayedMetrics={displayedMetrics} sidebarOpen={sidebarOpen} />
            )}
            {isReplayActive && replayTimeline && replaySnapshot && (
                <FlowTreeReplayBar
                    timeline={replayTimeline}
                    progress={replayState.progress}
                    currentTime={replayCurrentTime}
                    isPlaying={replayState.isPlaying}
                    speed={replayState.speed}
                    pacingMode={replayState.pacingMode}
                    visibleCount={replaySnapshot.visibleIds.size}
                    totalCount={nodes.length}
                    completedCount={replaySnapshot.completedIds.size}
                    onTogglePlay={handleReplayTogglePlay}
                    onRestart={handleReplayRestart}
                    onScrub={handleReplayScrub}
                    onCycleSpeed={handleReplayCycleSpeed}
                    onTogglePacingMode={handleReplayTogglePacing}
                    onClose={() => onExitReplay?.()}
                />
            )}
        </div>
    );
});

export default FlowTree;
