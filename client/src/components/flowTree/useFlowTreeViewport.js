import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { getViewportForBounds } from 'reactflow';

import {
    FLOWTREE_LAYOUT_NODE_DIMENSIONS,
    getSequenceBadgeBox,
} from './flowTreeGraphUtils';
import {
    fitViewportToDrawn,
    getDrawnBounds,
    getHierarchyViewport,
    getTopOverlayInset,
} from './flowTreeViewport';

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

const prefersReducedMotion = () => (
    typeof window !== 'undefined'
    && (Boolean(window.navigator?.webdriver) || Boolean(window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches))
);

export default function useFlowTreeViewport({
    nodes,
    graphNodes,
    isMobile,
    layoutMode,
    sidebarOpen,
    selectedNodeId,
    zoomTargetNodeId,
    scopeTransitionKey,
    flowTreeContainerRef,
}) {
    const [rfInstance, setRfInstance] = useState(null);
    const [isVisible, setIsVisible] = useState(false);
    const [flowViewport, setFlowViewport] = useState({ x: 0, y: 0, zoom: 1 });
    const processedScopeTransitionKeyRef = useRef(scopeTransitionKey);
    const pendingScopeTransitionKeyRef = useRef(null);
    const scopeRevealTimerRef = useRef(null);
    const scopeCenterFrameRef = useRef(null);
    const skipNextVisibleFitViewRef = useRef(false);
    const nodesRef = useRef(nodes);

    useEffect(() => {
        nodesRef.current = nodes;
    }, [nodes]);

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

    const setInitialViewport = useCallback((duration = 0) => {
        if (!rfInstance) return false;
        const effectiveDuration = prefersReducedMotion() ? 0 : duration;

        const containerRect = flowTreeContainerRef.current?.getBoundingClientRect();
        const dimensions = isMobile
            ? FLOWTREE_LAYOUT_NODE_DIMENSIONS.compact
            : FLOWTREE_LAYOUT_NODE_DIMENSIONS.regular;
        const graphBounds = getGraphBounds(nodesRef.current, dimensions);

        if (layoutMode !== 'hierarchy') {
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
    }, [flowTreeContainerRef, isMobile, layoutMode, rfInstance, sidebarOpen]);

    const handleReactFlowInit = useCallback((instance) => {
        setRfInstance((currentInstance) => currentInstance || instance);
    }, []);

    const handleMove = useCallback((_, nextViewport) => {
        if (nextViewport) {
            setFlowViewport(nextViewport);
        }
    }, []);

    const startFadeOut = useCallback(() => {
        skipNextVisibleFitViewRef.current = true;
        setIsVisible(false);
    }, []);

    useEffect(() => () => {
        if (scopeRevealTimerRef.current) clearTimeout(scopeRevealTimerRef.current);
        if (scopeCenterFrameRef.current) cancelAnimationFrame(scopeCenterFrameRef.current);
    }, []);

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

    useLayoutEffect(() => {
        if (processedScopeTransitionKeyRef.current !== scopeTransitionKey) {
            pendingScopeTransitionKeyRef.current = scopeTransitionKey;
        }

        if (pendingScopeTransitionKeyRef.current !== scopeTransitionKey) return undefined;
        if (renderedNodeSignature !== graphNodeSignature) return undefined;

        skipNextVisibleFitViewRef.current = true;
        processedScopeTransitionKeyRef.current = scopeTransitionKey;
        pendingScopeTransitionKeyRef.current = null;

        if (scopeRevealTimerRef.current) clearTimeout(scopeRevealTimerRef.current);
        if (scopeCenterFrameRef.current) cancelAnimationFrame(scopeCenterFrameRef.current);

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
    }, [flowTreeContainerRef, graphNodeSignature, isMobile, layoutMode, nodes, renderedNodeSignature, rfInstance, scopeTransitionKey, setInitialViewport]);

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

    return {
        isVisible,
        flowViewport,
        handleReactFlowInit,
        handleMove,
        startFadeOut,
    };
}
