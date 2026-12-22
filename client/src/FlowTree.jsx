import React, { useMemo, useEffect, useState, useCallback } from 'react';
import ReactFlow, {
    useNodesState,
    useEdgesState,
    getViewportForBounds,
} from 'reactflow';

import {
    DEFAULT_VIEW_SETTINGS,
    FLOWTREE_LAYOUT_NODE_DIMENSIONS,
    getSequenceBadgeBox,
} from './components/flowTree/flowTreeGraphUtils';
import {
    fitViewportToDrawn,
    getDrawnBounds,
    getHierarchyViewport,
    getTopOverlayInset,
} from './components/flowTree/flowTreeViewport';
import FlowTreeNode from './components/flowTree/FlowTreeNode';
import { FlowTreeEdgeStatsContext, flowTreeEdgeTypes as edgeTypes } from './components/flowTree/flowTreeEdges';
import FlowTreeEdgeStats from './components/flowTree/FlowTreeEdgeStats';
import useFlowTreeEdgeStats from './components/flowTree/useFlowTreeEdgeStats';
import { ACTIVE_GOAL_WINDOW_DAYS } from './hooks/useFlowTreeMetrics';
import useFlowTreeGraph from './components/flowTree/useFlowTreeGraph';
import useIsMobile from './hooks/useIsMobile';
import './FlowTree.css';
import 'reactflow/dist/style.css';
import styles from './FlowTree.module.css';
import EmptyState from './components/common/EmptyState';

const nodeTypes = {
    custom: FlowTreeNode,
};

const EMPTY_ARRAY = [];

function getGraphBounds(nodes, dimensions) {
    if (!nodes.length) return null;

    const bounds = nodes.reduce((acc, node) => {
        const width = node.width || dimensions.width;
        const height = node.height || dimensions.height;
        // A sequence step's number badge sits left of its node, so fit the view to include it.
        const minX = node.data?.sequencePosition != null
            ? getSequenceBadgeBox(node).x - getSequenceBadgeBox(node).halfWidth
            : node.position.x;
        const minY = node.position.y;
        const maxX = node.position.x + width;
        const maxY = node.position.y + height;

        return {
            minX: Math.min(acc.minX, minX),
            minY: Math.min(acc.minY, minY),
            maxX: Math.max(acc.maxX, maxX),
            maxY: Math.max(acc.maxY, maxY),
        };
    }, {
        minX: Infinity,
        minY: Infinity,
        maxX: -Infinity,
        maxY: -Infinity,
    });

    return {
        x: bounds.minX,
        y: bounds.minY,
        width: Math.max(bounds.maxX - bounds.minX, 1),
        height: Math.max(bounds.maxY - bounds.minY, 1),
    };
}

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
    timeStats = null,
}, ref) => {
    const [rfInstance, setRfInstance] = useState(null);
    const [isVisible, setIsVisible] = useState(false);
    const processedScopeTransitionKeyRef = React.useRef(scopeTransitionKey);
    const pendingScopeTransitionKeyRef = React.useRef(null);
    const scopeRevealTimerRef = React.useRef(null);
    const scopeCenterFrameRef = React.useRef(null);
    const skipNextVisibleFitViewRef = React.useRef(false);
    const flowTreeContainerRef = React.useRef(null);
    const isMobile = useIsMobile();

    React.useImperativeHandle(ref, () => ({
        startFadeOut: () => {
            skipNextVisibleFitViewRef.current = true;
            setIsVisible(false);
        }
    }), []);

    const { nodes: graphNodes, edges: graphEdges, metrics: graphMetrics } = useFlowTreeGraph({
        treeData, onNodeClick, onAddChild, selectedNodeId, viewSettings, evidenceGoalIds,
        metricsSummary, activities, activityGroups, programs, allowedGoalIds, focusGoalIds,
        deleteWarningGoalIds, isMobile, layoutMode,
        timeStats: viewSettings.showTimeSplit === false ? null : timeStats,
    });
    const [nodes, setNodes, onNodesChange] = useNodesState(graphNodes);
    // Read by setInitialViewport, so a node change (e.g. a sequence preview) refits without
    // re-running the fade-out effects that depend on that callback.
    const nodesRef = React.useRef(nodes);
    useEffect(() => {
        nodesRef.current = nodes;
    }, [nodes]);
    const [edges, setEdges, onEdgesChange] = useEdgesState(graphEdges);
    const showEmptyScopedProgramMessage = Boolean(scopedProgramName) && nodes.length === 0;

    const edgeStats = useFlowTreeEdgeStats(edges);
    const showNoActiveGoalsMessage = !showEmptyScopedProgramMessage
        && Boolean(viewSettings?.hideInactiveGoals)
        && nodes.length === 0;
    const emptyState = showEmptyScopedProgramMessage
        ? { title: `No visible goals in ${scopedProgramName}`, description: 'Show inactive or completed goals, or associate goals with this program.' }
        : (showNoActiveGoalsMessage
            ? { title: 'No active goals in this view', description: 'Show inactive goals or add a smaller goal beneath your ultimate goal to keep building the tree.' }
            : null);
    const renderedNodeSignature = useMemo(
        () => nodes.map((node) => node.id).join('|'),
        [nodes]
    );
    const renderedLayoutSignature = useMemo(
        () => nodes.map((node) => `${node.id}:${Math.round(node.position.x)},${Math.round(node.position.y)}`).join('|'),
        [nodes]
    );
    const graphNodeSignature = useMemo(
        () => graphNodes.map((node) => node.id).join('|'),
        [graphNodes]
    );
const prefersReducedMotion = () => (
    typeof window !== 'undefined'
    && (Boolean(window.navigator?.webdriver) || Boolean(window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches))
);

    const setInitialViewport = useCallback((duration = 0) => {
        if (!rfInstance) return false;
        const effectiveDuration = prefersReducedMotion() ? 0 : duration;

        const containerRect = flowTreeContainerRef.current?.getBoundingClientRect();
        const dimensions = isMobile
            ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
            : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
        const graphBounds = getGraphBounds(nodesRef.current, dimensions);

        if (layoutMode !== 'hierarchy') {
            // Fit to getGraphBounds (not fitView) so sequence number badges left of a node stay in view.
            if (graphBounds && containerRect?.width && containerRect?.height) {
                rfInstance.setViewport?.(getViewportForBounds(
                    graphBounds,
                    containerRect.width,
                    containerRect.height,
                    isMobile ? 0.06 : 0.1,
                    isMobile ? 1.6 : 2,
                    isMobile ? 0.08 : 0.2
                ), { duration: effectiveDuration });
                return true;
            }
            rfInstance.fitView({ padding: isMobile ? 0.08 : 0.2, duration: effectiveDuration });
            return true;
        }

        const viewport = getHierarchyViewport(
            graphBounds,
            containerRect?.width,
            containerRect?.height,
            isMobile,
            sidebarOpen
        );

        if (viewport) {
            rfInstance.setViewport?.(viewport, { duration: effectiveDuration });
            if (isMobile) {
                // The layout's node sizes don't match what phones draw (names wrap, labels are
                // narrower than their boxes), so once drawn, fit the real tree below the options.
                window.requestAnimationFrame(() => window.requestAnimationFrame(() => {
                    const container = flowTreeContainerRef.current;
                    const next = fitViewportToDrawn({
                        drawn: getDrawnBounds(container),
                        box: container?.getBoundingClientRect(),
                        viewport: rfInstance.getViewport?.() || viewport,
                        insets: { top: getTopOverlayInset(container) + 12, right: 16, bottom: 24, left: 16 },
                    });
                    if (next) rfInstance.setViewport?.(next, { duration: 0 });
                }));
            }
            return true;
        }

        rfInstance.fitView({ padding: isMobile ? 0.08 : 0.2, duration: effectiveDuration });
        return true;
    }, [isMobile, layoutMode, rfInstance, sidebarOpen]);

    const handleReactFlowInit = useCallback((instance) => {
        setRfInstance((currentInstance) => currentInstance || instance);
    }, []);

    useEffect(() => () => {
        if (scopeRevealTimerRef.current) {
            clearTimeout(scopeRevealTimerRef.current);
        }
        if (scopeCenterFrameRef.current) {
            cancelAnimationFrame(scopeCenterFrameRef.current);
        }
    }, []);

    useEffect(() => {
        setNodes(graphNodes);
        setEdges(graphEdges);
    }, [graphNodes, graphEdges, setNodes, setEdges]);

    useEffect(() => {
        if (rfInstance) {
            const hideTimer = setTimeout(() => setIsVisible(false), 0);
            const timer = setTimeout(() => {
                setInitialViewport(200);
                setTimeout(() => setIsVisible(true), 200);
            }, 100);
            return () => {
                clearTimeout(hideTimer);
                clearTimeout(timer);
            };
        }
        return undefined;
    }, [rfInstance, setInitialViewport]);

    React.useLayoutEffect(() => {
        if (processedScopeTransitionKeyRef.current !== scopeTransitionKey) {
            pendingScopeTransitionKeyRef.current = scopeTransitionKey;
        }

        if (pendingScopeTransitionKeyRef.current !== scopeTransitionKey) return undefined;
        if (renderedNodeSignature !== graphNodeSignature) return undefined;

        skipNextVisibleFitViewRef.current = true;
        processedScopeTransitionKeyRef.current = scopeTransitionKey;
        pendingScopeTransitionKeyRef.current = null;

        if (scopeRevealTimerRef.current) {
            clearTimeout(scopeRevealTimerRef.current);
        }
        if (scopeCenterFrameRef.current) {
            cancelAnimationFrame(scopeCenterFrameRef.current);
        }

        scopeCenterFrameRef.current = requestAnimationFrame(() => {
            scopeCenterFrameRef.current = null;

            const dimensions = isMobile
                ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
                : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
            const graphBounds = getGraphBounds(nodes, dimensions);

            if (rfInstance && layoutMode === 'hierarchy') {
                setInitialViewport(0);
            } else if (rfInstance && graphBounds) {
                const containerRect = flowTreeContainerRef.current?.getBoundingClientRect();
                const viewport = getViewportForBounds(
                    graphBounds,
                    containerRect.width,
                    containerRect.height,
                    isMobile ? 0.06 : 0.1,
                    isMobile ? 1.6 : 2,
                    isMobile ? 0.08 : 0.2
                );
                rfInstance.setViewport?.(viewport, { duration: 0 });
            } else if (rfInstance && nodes.length > 0) {
                rfInstance.fitView({ padding: isMobile ? 0.08 : 0.2, duration: 0 });
            }

            scopeRevealTimerRef.current = setTimeout(() => {
                setIsVisible(true);
                scopeRevealTimerRef.current = null;
            }, 60);
        });

        return undefined;
    }, [graphNodeSignature, isMobile, layoutMode, nodes, renderedNodeSignature, rfInstance, scopeTransitionKey, setInitialViewport]);

    useEffect(() => {
        if (rfInstance && renderedLayoutSignature && isVisible) {
            if (skipNextVisibleFitViewRef.current) {
                skipNextVisibleFitViewRef.current = false;
                return undefined;
            }
            const frameId = requestAnimationFrame(() => {
                setInitialViewport(220);
            });
            return () => cancelAnimationFrame(frameId);
        }
        return undefined;
    }, [renderedLayoutSignature, rfInstance, isVisible, setInitialViewport]);

    useEffect(() => {
        if (rfInstance) {
            if (prefersReducedMotion()) {
                const frameId = requestAnimationFrame(() => {
                    setInitialViewport(0);
                    setIsVisible(true);
                });
                return () => cancelAnimationFrame(frameId);
            }
            const hideTimer = setTimeout(() => setIsVisible(false), 0);

            const timer = setTimeout(() => {
                setInitialViewport(200);
                setTimeout(() => setIsVisible(true), 220);
            }, 220);

            return () => {
                clearTimeout(hideTimer);
                clearTimeout(timer);
            };
        }
        return undefined;
    }, [sidebarOpen, selectedNodeId, rfInstance, setInitialViewport]);

    useEffect(() => {
        if (!rfInstance || !zoomTargetNodeId || nodes.length === 0) return;

        const targetNode = nodes.find((node) => node.id === String(zoomTargetNodeId));
        if (!targetNode) return;

        const dimensions = isMobile
            ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
            : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
        const centerX = targetNode.position.x + ((targetNode.width || dimensions.width) / 2);
        const centerY = targetNode.position.y + ((targetNode.height || dimensions.height) / 2);

        requestAnimationFrame(() => {
            rfInstance.setCenter(centerX, centerY, {
                zoom: isMobile ? 0.9 : 1.1,
                duration: prefersReducedMotion() ? 0 : 260,
            });
            setIsVisible(true);
        });
    }, [isMobile, nodes, rfInstance, zoomTargetNodeId]);

    return (
        <div
            ref={flowTreeContainerRef}
            className={`${styles.flowTreeContainer} ${isVisible ? styles.flowTreeVisible : styles.flowTreeHidden}`}
        >
            <FlowTreeEdgeStatsContext.Provider value={edgeStats.context}>
            <ReactFlow
                nodes={nodes}
                edges={edges}
                {...edgeStats.handlers}
                onNodesChange={onNodesChange}
                onEdgesChange={onEdgesChange}
                nodeTypes={nodeTypes}
                edgeTypes={edgeTypes}
                onInit={handleReactFlowInit}
                fitView
                fitViewOptions={{ padding: isMobile ? 0.08 : 0.2 }}
                attributionPosition="bottom-left"
                minZoom={isMobile ? 0.06 : 0.1}
                maxZoom={isMobile ? 1.6 : 2}
                nodesConnectable={false}
                // Edges open their details by pointer; the share labels are the keyboard's way in.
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
            >
            </ReactFlow>
            </FlowTreeEdgeStatsContext.Provider>

            <FlowTreeEdgeStats {...edgeStats.card} />

            {emptyState && (
                <EmptyState
                    className={styles.emptyState}
                    title={emptyState.title}
                    description={emptyState.description}
                />
            )}

            {viewSettings.showMetricsOverlay && graphMetrics && (
                <div className={`${styles.metricsOverlay} ${sidebarOpen ? styles.metricsOverlayVertical : ''}`}>
                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Goals</div>
                        <div className={styles.metricItem} title="Total number of goals visible in this branch">Count: <span className={styles.metricValue}>{graphMetrics.row1.totalGoals}</span></div>
                        <div className={styles.metricItem} title="Number of goals marked as completed">Completed: <span className={styles.metricValue}>{graphMetrics.row1.completedGoals} ({graphMetrics.row1.pctCompleted}%)</span></div>
                        <div className={styles.metricItem} title="Number of goals that meet SMART criteria">SMART: <span className={styles.metricValue}>{graphMetrics.row1.smartGoals} ({graphMetrics.row1.pctSmart}%)</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Work Evidence</div>
                        <div className={styles.metricItem} title="Number of completed sessions linked to this branch">Completed Sessions: <span className={styles.metricValue}>{graphMetrics.row2.completedSessionsCount}</span></div>
                        <div className={styles.metricItem} title="Number of unique activity definitions mapped to this branch">Associated Activities: <span className={styles.metricValue}>{graphMetrics.row2.associatedActivitiesCount}</span></div>
                        <div className={styles.metricItem} title="Number of exact activity instances completed">Completed Activity Instances: <span className={styles.metricValue}>{graphMetrics.row2.completedInstancesCount}</span></div>
                        <div className={styles.metricItem} title="Total time tracked in associated sessions">Completed Session Time: <span className={styles.metricValue}>{graphMetrics.row2.totalSessionDuration}</span></div>
                        <div className={styles.metricItem} title="Total time tracked in exact activity instances">Completed Activity Time: <span className={styles.metricValue}>{graphMetrics.row2.totalInstanceDuration}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Pathways</div>
                        <div className={styles.metricItem} title={`Root-to-leaf branches whose lineage has a completed activity instance in the last ${activeGoalWindowDays} days`}>Active Branches: <span className={styles.metricValue}>{graphMetrics.row3.activeBranchesCount}</span></div>
                        <div className={styles.metricItem} title={`Root-to-leaf branches without any completed activity instance in the last ${activeGoalWindowDays} days`}>Inactive Branches: <span className={styles.metricValue}>{graphMetrics.row3.inactiveBranchesCount}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Momentum (7D)</div>
                        <div className={styles.metricItem} title="Sessions completed within the last 7 days">Sessions: <span className={styles.metricValue}>{graphMetrics.row4.recentSessionsCount}</span></div>
                        <div className={styles.metricItem} title="Activities completed within the last 7 days">Activities: <span className={styles.metricValue}>{graphMetrics.row4.recentInstancesCount}</span></div>
                        <div className={styles.metricItem} title="Total session time logged in the last 7 days">Time Spent: <span className={styles.metricValue}>{graphMetrics.row4.recentSessionDuration}</span></div>
                        <div className={styles.metricItem} title="Number of goals marked complete in the last 7 days">Goals Hit: <span className={styles.metricValue}>{graphMetrics.row4.recentCompletedGoalsCount}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Program Alignment</div>
                        <div className={styles.metricItem} title="Visible goals currently scheduled in an active program">Scheduled Goals: <span className={styles.metricValue}>{graphMetrics.row5.goalsInActiveProgramCount}</span></div>
                        <div className={styles.metricItem} title="Completed sessions that belong to a program day">Program Sessions: <span className={styles.metricValue}>{graphMetrics.row5.programSessionsCount}</span></div>
                        <div className={styles.metricItem} title="Percentage of recent tracking (7D) done through active programs">Focus Efficiency: <span className={styles.metricValue}>{graphMetrics.row5.programFocusEfficiency}%</span></div>
                    </div>
                </div>
            )}
        </div>
    );
});

export default FlowTree;
