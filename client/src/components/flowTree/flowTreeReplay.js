const toTimestamp = (value) => {
    if (!value) return null;
    const ms = new Date(value).getTime();
    return Number.isFinite(ms) ? ms : null;
};

/**
 * Build a deterministic, chronologically clamped timeline for replaying how a
 * FlowTree grew over time (creation sprouts and completion ignitions).
 */
export function buildReplayTimeline(nodes = [], edges = []) {
    if (!Array.isArray(nodes) || nodes.length === 0) {
        return {
            startTime: 0,
            endTime: 0,
            nodeTimings: new Map(),
            events: [],
        };
    }

    const nodeById = new Map(nodes.map((node) => [node.id, node]));
    const parentById = new Map();
    const childrenById = new Map(nodes.map((node) => [node.id, []]));

    (edges || []).forEach((edge) => {
        if (edge.data?.overlay || edge.data?.sequence) return;
        if (!nodeById.has(edge.source) || !nodeById.has(edge.target)) return;
        parentById.set(edge.target, edge.source);
        childrenById.get(edge.source).push(edge.target);
    });

    const rawCreatedById = new Map();
    let earliestValidCreated = Infinity;
    nodes.forEach((node) => {
        const ts = toTimestamp(node.data?.created_at);
        if (ts != null) {
            rawCreatedById.set(node.id, ts);
            if (ts < earliestValidCreated) earliestValidCreated = ts;
        }
    });

    const fallbackBaseTime = Number.isFinite(earliestValidCreated)
        ? earliestValidCreated
        : Date.now();

    const effectiveCreatedById = new Map();
    const visited = new Set();

    const resolveCreated = (nodeId, parentCreatedAt = null) => {
        if (visited.has(nodeId)) return;
        visited.add(nodeId);

        const own = rawCreatedById.get(nodeId);
        let effective = own ?? parentCreatedAt ?? fallbackBaseTime;
        if (parentCreatedAt != null && effective < parentCreatedAt) {
            // Never allow a child to sprout before its parent appears.
            effective = parentCreatedAt;
        }
        effectiveCreatedById.set(nodeId, effective);

        (childrenById.get(nodeId) || []).forEach((childId) => {
            resolveCreated(childId, effective);
        });
    };

    nodes
        .filter((node) => !parentById.has(node.id))
        .forEach((root) => resolveCreated(root.id, null));
    nodes.forEach((node) => resolveCreated(node.id, null));

    const nodeTimings = new Map();
    const events = [];
    let startTime = Infinity;
    let endTime = -Infinity;

    nodes.forEach((node) => {
        const createdAt = effectiveCreatedById.get(node.id) ?? fallbackBaseTime;
        const isCompleted = Boolean(node.data?.completed);
        let completedAt = null;
        if (isCompleted) {
            const rawCompleted = toTimestamp(node.data?.completed_at);
            completedAt = rawCompleted != null ? Math.max(rawCompleted, createdAt) : createdAt;
        }

        nodeTimings.set(node.id, { createdAt, completedAt });

        if (createdAt < startTime) startTime = createdAt;
        if (createdAt > endTime) endTime = createdAt;
        events.push({
            time: createdAt,
            kind: 'created',
            nodeId: node.id,
            label: node.data?.label || '',
        });

        if (completedAt != null) {
            if (completedAt > endTime) endTime = completedAt;
            events.push({
                time: completedAt,
                kind: 'completed',
                nodeId: node.id,
                label: node.data?.label || '',
            });
        }
    });

    const kindRank = (kind) => (kind === 'created' ? 0 : 1);
    events.sort((a, b) => (
        a.time !== b.time
            ? a.time - b.time
            : kindRank(a.kind) - kindRank(b.kind)
    ));

    if (!Number.isFinite(startTime)) startTime = fallbackBaseTime;
    if (!Number.isFinite(endTime) || endTime <= startTime) {
        endTime = startTime + 1000;
    }

    return {
        startTime,
        endTime,
        nodeTimings,
        events,
    };
}

/**
 * Convert normalized playback progress (0..1) into a timestamp, supporting both
 * proportional calendar time and even milestone-by-milestone event pacing.
 */
export function progressToReplayTime(timeline, progress, pacingMode = 'calendar') {
    const clamped = Math.max(0, Math.min(1, Number(progress) || 0));
    const { startTime, endTime, events } = timeline;
    if (clamped <= 0) return startTime;
    if (clamped >= 1) return endTime;

    if (pacingMode === 'events' && events.length >= 2) {
        const scaled = clamped * (events.length - 1);
        const index = Math.floor(scaled);
        const frac = scaled - index;
        const left = events[index].time;
        const right = events[Math.min(index + 1, events.length - 1)].time;
        return left + ((right - left) * frac);
    }

    return startTime + ((endTime - startTime) * clamped);
}

/**
 * Convert a timestamp back into normalized progress (0..1) for rendering event ticks
 * along the scrubber track.
 */
export function replayTimeToProgress(timeline, time, pacingMode = 'calendar') {
    const { startTime, endTime, events } = timeline;
    if (pacingMode === 'events' && events.length >= 2) {
        const idx = events.findIndex((event) => event.time >= time);
        if (idx <= 0) return 0;
        return idx / (events.length - 1);
    }
    const span = Math.max(endTime - startTime, 1);
    return Math.max(0, Math.min(1, (time - startTime) / span));
}

/**
 * Evaluate cumulative and rolling-window session/activity metrics at a specific
 * replay timestamp using the compact event arrays returned by `include_timeline=1`.
 */
export function deriveReplaySessionMetricsAt(metricsSummary, currentTimeMs, windowDays = 7) {
    if (!metricsSummary || !Array.isArray(metricsSummary.session_events)) {
        return null;
    }

    const safeWindowDays = Math.max(1, Number(windowDays) || Number(metricsSummary.window_days) || 7);
    const cutoffMs = currentTimeMs - (safeWindowDays * 24 * 60 * 60 * 1000);

    let completedSessionsCount = 0;
    let totalSessionDurationSeconds = 0;
    let recentSessionsCount = 0;
    let recentSessionDurationSeconds = 0;
    let programSessionsCount = 0;
    let recentProgramSessionsCount = 0;

    const sessionEvents = metricsSummary.session_events || [];
    for (let i = 0; i < sessionEvents.length; i += 1) {
        const [ts, dur, isProg] = sessionEvents[i];
        if (ts > currentTimeMs) break;
        completedSessionsCount += 1;
        totalSessionDurationSeconds += dur || 0;
        const isRecent = ts >= cutoffMs;
        if (isRecent) {
            recentSessionsCount += 1;
            recentSessionDurationSeconds += dur || 0;
        }
        if (isProg) {
            programSessionsCount += 1;
            if (isRecent) recentProgramSessionsCount += 1;
        }
    }

    let completedInstancesCount = 0;
    let totalInstanceDurationSeconds = 0;
    let recentInstancesCount = 0;
    const recentEvidenceGoalIds = new Set();

    const instanceEvents = metricsSummary.instance_events || [];
    for (let i = 0; i < instanceEvents.length; i += 1) {
        const [ts, dur, goalIds] = instanceEvents[i];
        if (ts > currentTimeMs) break;
        completedInstancesCount += 1;
        totalInstanceDurationSeconds += dur || 0;
        if (ts >= cutoffMs) {
            recentInstancesCount += 1;
            if (Array.isArray(goalIds)) {
                for (let j = 0; j < goalIds.length; j += 1) {
                    recentEvidenceGoalIds.add(String(goalIds[j]));
                }
            }
        }
    }

    return {
        summary: {
            window_days: safeWindowDays,
            completed_sessions_count: completedSessionsCount,
            completed_instances_count: completedInstancesCount,
            total_session_duration_seconds: totalSessionDurationSeconds,
            total_instance_duration_seconds: totalInstanceDurationSeconds,
            recent_sessions_count: recentSessionsCount,
            recent_instances_count: recentInstancesCount,
            recent_session_duration_seconds: recentSessionDurationSeconds,
            program_sessions_count: programSessionsCount,
            recent_program_sessions_count: recentProgramSessionsCount,
        },
        recentEvidenceGoalIds,
    };
}

/**
 * Roll up per-goal activity seconds and last_activity_at at a replay timestamp so
 * sibling time splits and effort heatmaps animate live during Growth Replay.
 */
export function deriveReplayGoalTimeStatsAt(
    metricsSummary,
    currentTimeMs,
    { windowDays = 7, allTime = false, parentById = new Map() } = {}
) {
    if (!metricsSummary || !Array.isArray(metricsSummary.instance_events)) {
        return null;
    }

    const safeWindowDays = Math.max(1, Number(windowDays) || Number(metricsSummary.window_days) || 7);
    const cutoffMs = allTime ? -Infinity : currentTimeMs - (safeWindowDays * 24 * 60 * 60 * 1000);
    const secondsByGoal = new Map();
    const lastActivityByGoal = new Map();

    const instanceEvents = metricsSummary.instance_events;
    for (let i = 0; i < instanceEvents.length; i += 1) {
        const [ts, dur, goalIds] = instanceEvents[i];
        if (ts > currentTimeMs) break;
        if (ts < cutoffMs || !Array.isArray(goalIds)) continue;

        const reached = new Set();
        for (let j = 0; j < goalIds.length; j += 1) {
            let cursor = String(goalIds[j]);
            while (cursor && !reached.has(cursor)) {
                reached.add(cursor);
                cursor = parentById?.get ? (parentById.get(cursor) || null) : null;
            }
        }

        const duration = Number(dur) || 0;
        reached.forEach((goalId) => {
            secondsByGoal.set(goalId, (secondsByGoal.get(goalId) || 0) + duration);
            const prevTs = lastActivityByGoal.get(goalId) || 0;
            if (ts > prevTs) lastActivityByGoal.set(goalId, ts);
        });
    }

    const goals = {};
    secondsByGoal.forEach((seconds, goalId) => {
        const lastTs = lastActivityByGoal.get(goalId);
        goals[goalId] = {
            seconds,
            last_activity_at: lastTs ? new Date(lastTs).toISOString() : null,
        };
    });

    return {
        window_days: allTime ? null : safeWindowDays,
        goals,
    };
}
