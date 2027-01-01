import { useCallback, useEffect, useMemo, useState } from 'react';

import {
    buildReplayTimeline,
    deriveReplayGoalTimeStatsAt,
    progressToReplayTime,
} from './flowTreeReplay';
import { siblingShares } from './flowTreeTimeStats';

const REPLAY_BASE_DURATION_MS = 14000;
const REPLAY_SPEEDS = [1, 2, 4];

export default function useFlowTreeReplay({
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
}) {
    const [replayState, setReplayState] = useState({
        progress: 0,
        isPlaying: true,
        speed: 1,
        pacingMode: 'calendar',
    });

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

    return {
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
    };
}
