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
import FlowTreeReplayBar from './components/flowTree/FlowTreeReplayBar';
import LevelGuidesOverlay from './components/flowTree/LevelGuidesOverlay';
import { FlowTreeEdgeStatsContext, flowTreeEdgeTypes as edgeTypes } from './components/flowTree/flowTreeEdges';
import FlowTreeEdgeStats from './components/flowTree/FlowTreeEdgeStats';
import useFlowTreeEdgeStats from './components/flowTree/useFlowTreeEdgeStats';
import {
    buildReplayTimeline,
    deriveReplayGoalTimeStatsAt,
    deriveReplaySessionMetricsAt,
    progressToReplayTime,
} from './components/flowTree/flowTreeReplay';
import { getEffortHeatColor, siblingShares } from './components/flowTree/flowTreeTimeStats';
import {
    ACTIVE_GOAL_WINDOW_DAYS,
    buildGraphMetricsFromSummary,
    getActiveLineageIds,
} from './hooks/useFlowTreeMetrics';
import useFlowTreeGraph from './components/flowTree/useFlowTreeGraph';
import useIsMobile from './hooks/useIsMobile';
import { useGoalLevels } from './contexts/GoalLevelsContext';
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
        const radialAlign = node.data?.radialLabelAlign;
        const badgeBox = node.data?.sequencePosition != null ? getSequenceBadgeBox(node) : null;
        let minX = node.position.x;
        let maxX = node.position.x + width;
        let maxY = node.position.y + height;

        if (radialAlign === 'left') {
            minX = node.position.x - Math.max(width - 30, 0);
            maxX = node.position.x + 30;
        } else if (radialAlign === 'center') {
            minX = node.position.x - (width / 2);
            maxX = node.position.x + (width / 2);
            maxY = node.position.y + height + 24;
        }

        if (badgeBox) {
            minX = Math.min(minX, badgeBox.x - badgeBox.halfWidth);
            maxX = Math.max(maxX, badgeBox.x + badgeBox.halfWidth);
        }
        const minY = node.position.y;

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

const getFlowZoomBucket = (zoom) => {
    if (zoom < 0.36) return 'overview';
    if (zoom < 0.62) return 'mid';
    return 'detail';
};

const REPLAY_BASE_DURATION_MS = 14000;
const REPLAY_SPEEDS = [1, 2, 4];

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
}, ref) => {
    const [rfInstance, setRfInstance] = useState(null);
    const [isVisible, setIsVisible] = useState(false);
    const [flowViewport, setFlowViewport] = useState({ x: 0, y: 0, zoom: 1 });
    const [hoveredNodeId, setHoveredNodeId] = useState(null);
    const [replayState, setReplayState] = useState({
        progress: 0,
        isPlaying: true,
        speed: 1,
        pacingMode: 'calendar',
    });
    const { getGoalColor } = useGoalLevels();
    const completedGoalColor = getGoalColor('Completed') || '#FFD700';
    const processedScopeTransitionKeyRef = React.useRef(scopeTransitionKey);
    const pendingScopeTransitionKeyRef = React.useRef(null);
    const scopeRevealTimerRef = React.useRef(null);
    const scopeCenterFrameRef = React.useRef(null);
    const hoverLeaveTimerRef = React.useRef(null);
    const skipNextVisibleFitViewRef = React.useRef(false);
    const flowTreeContainerRef = React.useRef(null);
    const isMobile = useIsMobile();

    React.useImperativeHandle(ref, () => ({
        startFadeOut: () => {
            skipNextVisibleFitViewRef.current = true;
            setIsVisible(false);
        }
    }), []);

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
                const nextViewport = getViewportForBounds(
                    graphBounds,
                    containerRect.width,
                    containerRect.height,
                    isMobile ? 0.06 : 0.1,
                    isMobile ? 1.6 : 2,
                    isMobile ? 0.08 : 0.2
                );
                setFlowViewport(nextViewport);
                rfInstance.setViewport?.(nextViewport, { duration: effectiveDuration });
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
            setFlowViewport(viewport);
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
                    if (next) {
                        setFlowViewport(next);
                        rfInstance.setViewport?.(next, { duration: 0 });
                    }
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
        if (hoverLeaveTimerRef.current) {
            clearTimeout(hoverLeaveTimerRef.current);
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
                setFlowViewport(viewport);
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

    const semanticZoomEnabled = viewSettings?.semanticZoom !== false;
    const hoverSpotlightEnabled = viewSettings?.hoverSpotlight !== false;
    const showLevelGuidesEnabled = viewSettings?.showLevelGuides !== false;
    const showMetricsOverlay = Boolean(viewSettings?.showMetricsOverlay);

    const { lineageSpotlightIds, hoveredSubtreeIds } = useMemo(() => {
        if (!hoverSpotlightEnabled || !hoveredNodeId) {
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

        const subtree = new Set([hoveredNodeId]);
        const queue = [hoveredNodeId];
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
        let cursor = parentById.get(hoveredNodeId);
        while (cursor && !spotlight.has(cursor)) {
            spotlight.add(cursor);
            cursor = parentById.get(cursor);
        }
        return { lineageSpotlightIds: spotlight, hoveredSubtreeIds: subtree };
    }, [edges, hoverSpotlightEnabled, hoveredNodeId]);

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

    const replayTimeline = useMemo(() => (
        isReplayActive ? buildReplayTimeline(nodes, edges) : null
    ), [edges, isReplayActive, nodes]);

    useEffect(() => {
        if (!isReplayActive) return undefined;
        let frameId = null;
        let lastFrameTime = null;
        let startedFresh = false;

        const tick = (now) => {
            if (!startedFresh) {
                startedFresh = true;
                lastFrameTime = now;
                setReplayState((prev) => ({ ...prev, progress: 0, isPlaying: true }));
                frameId = requestAnimationFrame(tick);
                return;
            }
            const dt = Math.min(now - lastFrameTime, 100);
            lastFrameTime = now;
            setReplayState((prev) => {
                if (!prev.isPlaying) return prev;
                const nextProgress = Math.min(1, prev.progress + ((dt * prev.speed) / REPLAY_BASE_DURATION_MS));
                if (nextProgress >= 1) {
                    return { ...prev, progress: 1, isPlaying: false };
                }
                return { ...prev, progress: nextProgress };
            });
            frameId = requestAnimationFrame(tick);
        };

        frameId = requestAnimationFrame(tick);
        return () => {
            if (frameId != null) cancelAnimationFrame(frameId);
        };
    }, [isReplayActive]);

    useEffect(() => {
        if (!isReplayActive || !onExitReplay) return undefined;
        const handleKeyDown = (event) => {
            if (event.key === 'Escape') {
                onExitReplay();
            }
        };
        window.addEventListener('keydown', handleKeyDown);
        return () => window.removeEventListener('keydown', handleKeyDown);
    }, [isReplayActive, onExitReplay]);

    const replayCurrentTime = useMemo(() => (
        isReplayActive && replayTimeline
            ? progressToReplayTime(replayTimeline, replayState.progress, replayState.pacingMode)
            : null
    ), [isReplayActive, replayState.pacingMode, replayState.progress, replayTimeline]);

    const replaySnapshot = useMemo(() => {
        if (!isReplayActive || !replayTimeline || replayCurrentTime == null) return null;
        const span = Math.max(replayTimeline.endTime - replayTimeline.startTime, 1);
        const pulseWindow = span * 0.035;
        const visibleIds = new Set();
        const completedIds = new Set();
        const sproutedIds = new Set();
        const ignitedIds = new Set();

        replayTimeline.nodeTimings.forEach(({ createdAt, completedAt }, id) => {
            if (replayCurrentTime >= createdAt) {
                visibleIds.add(id);
                if (replayState.progress > 0 && (replayCurrentTime - createdAt) <= pulseWindow) {
                    sproutedIds.add(id);
                }
            }
            if (completedAt != null && replayCurrentTime >= completedAt) {
                completedIds.add(id);
                if (replayState.progress > 0 && (replayCurrentTime - completedAt) <= pulseWindow) {
                    ignitedIds.add(id);
                }
            }
        });

        return { visibleIds, completedIds, sproutedIds, ignitedIds };
    }, [isReplayActive, replayCurrentTime, replayState.progress, replayTimeline]);

    const handleReplayTogglePlay = useCallback(() => {
        setReplayState((prev) => ({
            ...prev,
            progress: !prev.isPlaying && prev.progress >= 0.999 ? 0 : prev.progress,
            isPlaying: !prev.isPlaying,
        }));
    }, []);

    const handleReplayRestart = useCallback(() => {
        setReplayState((prev) => ({ ...prev, progress: 0, isPlaying: true }));
    }, []);

    const handleReplayScrub = useCallback((nextProgress) => {
        setReplayState((prev) => ({
            ...prev,
            progress: Math.max(0, Math.min(1, nextProgress)),
            isPlaying: false,
        }));
    }, []);

    const handleReplayCycleSpeed = useCallback(() => {
        setReplayState((prev) => {
            const idx = REPLAY_SPEEDS.indexOf(prev.speed);
            return { ...prev, speed: REPLAY_SPEEDS[(idx + 1) % REPLAY_SPEEDS.length] };
        });
    }, []);

    const handleReplayTogglePacing = useCallback(() => {
        setReplayState((prev) => ({
            ...prev,
            pacingMode: prev.pacingMode === 'calendar' ? 'events' : 'calendar',
        }));
    }, []);

    const displayedMetrics = useMemo(() => {
        if (!showMetricsOverlay) return null;
        if (replaySnapshot && metricsContext && replayCurrentTime != null) {
            const replayRawNodes = metricsContext.rawNodes
                .filter((node) => replaySnapshot.visibleIds.has(node.id))
                .map((node) => ({
                    ...node,
                    data: {
                        ...node.data,
                        completed: replaySnapshot.completedIds.has(node.id),
                    },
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

    const displayNodes = useMemo(() => {
        return nodes.map((node) => {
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
                const isHovered = node.id === hoveredNodeId;
                classes.push(isSpotlight
                    ? (isHovered ? 'flowtree-spotlight-hovered' : 'flowtree-spotlight-active')
                    : 'flowtree-spotlight-dimmed');
            }

            const className = classes.filter(Boolean).join(' ');
            if (nextData === node.data && className === (node.className || '')) return node;
            return { ...node, data: nextData, className };
        });
    }, [hoveredNodeId, lineageSpotlightIds, nodes, replaySnapshot]);

    const showTimeSplitEnabled = viewSettings?.showTimeSplit !== false;
    const showEffortHeatmapEnabled = viewSettings?.showEffortHeatmap !== false;
    const timeSplitAllTime = Boolean(viewSettings?.timeSplitAllTime);

    const replayTimeShares = useMemo(() => {
        if (!isReplayActive || !replaySnapshot || replayCurrentTime == null || !metricsContext) return null;
        if (!showTimeSplitEnabled && !showEffortHeatmapEnabled) return null;
        const replayGoalStats = deriveReplayGoalTimeStatsAt(metricsSummary, replayCurrentTime, {
            windowDays: activeGoalWindowDays,
            allTime: timeSplitAllTime,
            parentById: metricsContext.parentById,
        });
        if (!replayGoalStats) return null;
        const visibleChildrenByParent = new Map();
        metricsContext.childrenById.forEach((childIds, parentId) => {
            if (!replaySnapshot.visibleIds.has(parentId)) return;
            const visibleChildren = childIds.filter((id) => replaySnapshot.visibleIds.has(id));
            if (visibleChildren.length > 0) {
                visibleChildrenByParent.set(parentId, visibleChildren);
            }
        });
        return {
            windowDays: replayGoalStats.window_days,
            shares: siblingShares(visibleChildrenByParent, replayGoalStats.goals),
        };
    }, [
        activeGoalWindowDays,
        isReplayActive,
        metricsContext,
        metricsSummary,
        replayCurrentTime,
        replaySnapshot,
        showEffortHeatmapEnabled,
        showTimeSplitEnabled,
        timeSplitAllTime,
    ]);

    const displayEdges = useMemo(() => {
        return edges.map((edge) => {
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
                        if (edge.data?.timeShare) {
                            nextData = { ...edge.data, timeShare: null };
                        }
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
                            if (shareVal != null && shareVal >= 0.45) {
                                classes.push('effort-heatmap-hot');
                            }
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
                                    ? {
                                        ...edge.data.timeShare,
                                        ...replayShareEntry,
                                        windowDays: replayTimeShares.windowDays,
                                    }
                                    : null,
                            };
                        }
                    }
                }
            } else if (lineageSpotlightIds) {
                const isSpotlight = lineageSpotlightIds.has(edge.source)
                    && lineageSpotlightIds.has(edge.target);
                classes.push(isSpotlight
                    ? 'flowtree-spotlight-edge-active'
                    : 'flowtree-spotlight-edge-dimmed');
            }

            const className = classes.filter(Boolean).join(' ');
            if (nextStyle === edge.style && nextData === edge.data && className === (edge.className || '')) return edge;
            return { ...edge, style: nextStyle, data: nextData, className };
        });
    }, [
        completedGoalColor,
        edges,
        lineageSpotlightIds,
        replaySnapshot,
        replayTimeShares,
        showEffortHeatmapEnabled,
        showTimeSplitEnabled,
    ]);

    const handleMove = useCallback((_, nextViewport) => {
        if (nextViewport) {
            setFlowViewport(nextViewport);
        }
    }, []);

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
        if (hoverLeaveTimerRef.current) {
            clearTimeout(hoverLeaveTimerRef.current);
        }
        hoverLeaveTimerRef.current = setTimeout(() => {
            hoverLeaveTimerRef.current = null;
            setHoveredNodeId(null);
        }, 65);
    }, [hoverSpotlightEnabled]);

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

            {viewSettings.showMetricsOverlay && displayedMetrics && (
                <div className={`${styles.metricsOverlay} ${sidebarOpen ? styles.metricsOverlayVertical : ''}`}>
                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Goals</div>
                        <div className={styles.metricItem} title="Total number of goals visible in this branch">Count: <span className={styles.metricValue}>{displayedMetrics.row1.totalGoals}</span></div>
                        <div className={styles.metricItem} title="Number of goals marked as completed">Completed: <span className={styles.metricValue}>{displayedMetrics.row1.completedGoals} ({displayedMetrics.row1.pctCompleted}%)</span></div>
                        <div className={styles.metricItem} title="Number of goals that meet SMART criteria">SMART: <span className={styles.metricValue}>{displayedMetrics.row1.smartGoals} ({displayedMetrics.row1.pctSmart}%)</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Work Evidence</div>
                        <div className={styles.metricItem} title="Number of completed sessions linked to this branch">Completed Sessions: <span className={styles.metricValue}>{displayedMetrics.row2.completedSessionsCount}</span></div>
                        <div className={styles.metricItem} title="Number of unique activity definitions mapped to this branch">Associated Activities: <span className={styles.metricValue}>{displayedMetrics.row2.associatedActivitiesCount}</span></div>
                        <div className={styles.metricItem} title="Number of exact activity instances completed">Completed Activity Instances: <span className={styles.metricValue}>{displayedMetrics.row2.completedInstancesCount}</span></div>
                        <div className={styles.metricItem} title="Total time tracked in associated sessions">Completed Session Time: <span className={styles.metricValue}>{displayedMetrics.row2.totalSessionDuration}</span></div>
                        <div className={styles.metricItem} title="Total time tracked in exact activity instances">Completed Activity Time: <span className={styles.metricValue}>{displayedMetrics.row2.totalInstanceDuration}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Pathways</div>
                        <div className={styles.metricItem} title={`Root-to-leaf branches whose lineage has a completed activity instance in the last ${displayedMetrics.windowDays} days`}>Active Branches: <span className={styles.metricValue}>{displayedMetrics.row3.activeBranchesCount}</span></div>
                        <div className={styles.metricItem} title={`Root-to-leaf branches without any completed activity instance in the last ${displayedMetrics.windowDays} days`}>Inactive Branches: <span className={styles.metricValue}>{displayedMetrics.row3.inactiveBranchesCount}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Momentum ({displayedMetrics.windowDays}D)</div>
                        <div className={styles.metricItem} title={`Sessions completed within the last ${displayedMetrics.windowDays} days`}>Sessions: <span className={styles.metricValue}>{displayedMetrics.row4.recentSessionsCount}</span></div>
                        <div className={styles.metricItem} title={`Activities completed within the last ${displayedMetrics.windowDays} days`}>Activities: <span className={styles.metricValue}>{displayedMetrics.row4.recentInstancesCount}</span></div>
                        <div className={styles.metricItem} title={`Total session time logged in the last ${displayedMetrics.windowDays} days`}>Time Spent: <span className={styles.metricValue}>{displayedMetrics.row4.recentSessionDuration}</span></div>
                        <div className={styles.metricItem} title={`Number of goals marked complete in the last ${displayedMetrics.windowDays} days`}>Goals Hit: <span className={styles.metricValue}>{displayedMetrics.row4.recentCompletedGoalsCount}</span></div>
                    </div>

                    <div className={styles.metricsRow}>
                        <div className={styles.metricsRowTitle}>Program Alignment</div>
                        <div className={styles.metricItem} title="Visible goals currently covered by an active program">Scheduled Goals: <span className={styles.metricValue}>{displayedMetrics.row5.goalsInActiveProgramCount}</span></div>
                        <div className={styles.metricItem} title="Completed sessions that belong to a program day">Program Sessions: <span className={styles.metricValue}>{displayedMetrics.row5.programSessionsCount}</span></div>
                        <div className={styles.metricItem} title={`Percentage of recent tracking (${displayedMetrics.windowDays}D) done through active programs`}>Focus Efficiency: <span className={styles.metricValue}>{displayedMetrics.row5.programFocusEfficiency}%</span></div>
                    </div>
                </div>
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
