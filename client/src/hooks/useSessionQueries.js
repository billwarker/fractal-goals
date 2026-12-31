import { useInfiniteQuery, useQuery } from '@tanstack/react-query';
import { ACTIVE_GOAL_WINDOW_DAYS } from './useFlowTreeMetrics';
import { fractalApi } from '../utils/api';
import { queryKeys } from './queryKeys';

export function useSessions(rootId) {
    const isReady = Boolean(rootId);

    return useQuery({
        queryKey: queryKeys.sessions(rootId),
        queryFn: async () => {
            const res = await fractalApi.getSessions(rootId, { limit: 50 });
            return res.data.sessions || res.data;
        },
        enabled: isReady,
        staleTime: 60 * 1000,
    });
}

export function useActiveSession(userId, rootId) {
    return useQuery({
        queryKey: queryKeys.activeSession(userId, rootId),
        queryFn: async () => {
            const res = await fractalApi.getActiveSession(rootId);
            return res.data?.active_session || null;
        },
        enabled: Boolean(userId && rootId),
        staleTime: 15 * 1000,
    });
}

export function useActivityInstantiationSummary(rootId) {
    const isReady = Boolean(rootId);

    return useQuery({
        queryKey: queryKeys.activityInstantiationSummary(rootId),
        queryFn: async () => {
            const res = await fractalApi.getActivityInstantiationSummary(rootId);
            if (res.data?.summary_by_activity) return res.data.summary_by_activity;
            return Object.fromEntries(
                Object.entries(res.data?.latest_by_activity || {}).map(([activityId, lastUsedAt]) => [
                    activityId,
                    { last_used_at: lastUsedAt, instance_count: null, average_duration_seconds: null },
                ])
            );
        },
        enabled: isReady,
        staleTime: 2 * 60 * 1000,
    });
}

export function useFlowTreeEvidence(rootId, days = ACTIVE_GOAL_WINDOW_DAYS) {
    const isReady = Boolean(rootId);

    return useQuery({
        queryKey: queryKeys.sessionsEvidenceGoals(rootId, days),
        queryFn: async () => {
            const res = await fractalApi.getSessionEvidenceGoals(rootId, { days });
            return res.data || { goal_ids: [], window_days: days };
        },
        enabled: isReady,
        staleTime: 60 * 1000,
    });
}

/** The FlowTree's time split and edge details (GET …/goals/time-stats); `days` null for all time. */
export function useGoalTimeStats(rootId, days, { enabled = true } = {}) {
    return useQuery({
        queryKey: queryKeys.goalTimeStats(rootId, days ?? 'all'),
        queryFn: async () => (await fractalApi.getGoalTimeStats(rootId, days)).data || { goals: {} },
        enabled: Boolean(rootId) && enabled,
        staleTime: 60 * 1000,
    });
}

export function useFlowtreeSessionMetrics(rootId, goalIds = [], options = {}) {
    const normalizedGoalIds = Array.isArray(goalIds)
        ? [...new Set(goalIds.map((goalId) => String(goalId)).filter(Boolean))].sort()
        : [];
    const days = options.days || ACTIVE_GOAL_WINDOW_DAYS;
    const includeTimeline = Boolean(options.includeTimeline);
    const isReady = Boolean(rootId) && normalizedGoalIds.length > 0 && options.enabled !== false;

    return useQuery({
        queryKey: queryKeys.sessionsFlowtreeMetrics(rootId, normalizedGoalIds, days, includeTimeline),
        queryFn: async () => {
            const res = await fractalApi.getFlowtreeSessionMetrics(rootId, {
                goal_ids: normalizedGoalIds,
                days,
                ...(includeTimeline ? { include_timeline: 1 } : {}),
            });
            return res.data;
        },
        enabled: isReady,
        staleTime: 60 * 1000,
        placeholderData: options.keepPrevious ? (previousData) => previousData : undefined,
    });
}

function normalizeSessionSearchFilters(filters = {}) {
    const normalized = {
        completed: filters.completed || 'all',
        sort_by: filters.sort_by || 'session_start',
        sort_order: filters.sort_order || 'desc',
        timezone: filters.timezone || 'UTC',
    };

    if (filters.range_start) {
        normalized.range_start = filters.range_start;
    }
    if (filters.range_end) {
        normalized.range_end = filters.range_end;
    }

    if (filters.duration_operator && filters.duration_minutes !== undefined) {
        normalized.duration_operator = filters.duration_operator;
        normalized.duration_minutes = filters.duration_minutes;
    }

    if (filters.heatmap_metric) {
        normalized.heatmap_metric = filters.heatmap_metric;
    }

    if (Array.isArray(filters.activity_ids) && filters.activity_ids.length > 0) {
        normalized.activity_ids = [...filters.activity_ids].filter(Boolean).sort();
    }

    if (Array.isArray(filters.goal_ids) && filters.goal_ids.length > 0) {
        normalized.goal_ids = [...filters.goal_ids].filter(Boolean).sort();
    }

    return normalized;
}

export function useSessionsSearch(rootId, filters = {}, pageSize = 10) {
    const isReady = Boolean(rootId);
    const normalizedFilters = normalizeSessionSearchFilters(filters);

    return useInfiniteQuery({
        queryKey: queryKeys.sessionsSearch(rootId, normalizedFilters),
        queryFn: async ({ pageParam = 0 }) => {
            const res = await fractalApi.getSessions(rootId, {
                ...normalizedFilters,
                limit: pageSize,
                offset: pageParam,
            });
            return res.data;
        },
        initialPageParam: 0,
        getNextPageParam: (lastPage) => {
            if (!lastPage?.pagination?.has_more) return undefined;
            return (lastPage.pagination.offset || 0) + (lastPage.pagination.limit || pageSize);
        },
        placeholderData: (previousData) => previousData,
        enabled: isReady,
        staleTime: 60 * 1000,
    });
}

export function useSessionsHeatmap(rootId, filters = {}) {
    const isReady = Boolean(rootId);
    const normalizedFilters = normalizeSessionSearchFilters(filters);

    return useQuery({
        queryKey: queryKeys.sessionsHeatmap(rootId, normalizedFilters),
        queryFn: async () => {
            const res = await fractalApi.getSessionsHeatmap(rootId, normalizedFilters);
            return res.data;
        },
        placeholderData: (previousData) => previousData,
        enabled: isReady,
        staleTime: 60 * 1000,
    });
}

/**
 * A session's detail for read-only views beside the session page (the Programs Days tab's
 * logged cards and their comparisons). Shares the session page's cache entry.
 */
export function sessionDetailQueryOptions(rootId, sessionId) {
    return {
        queryKey: queryKeys.session(rootId, sessionId),
        queryFn: async () => (await fractalApi.getSession(rootId, sessionId)).data,
        enabled: Boolean(rootId && sessionId),
        staleTime: 60 * 1000,
    };
}

export function useSessionDetail(rootId, sessionId) {
    const isReady = Boolean(rootId && sessionId);

    return useQuery({
        queryKey: queryKeys.session(rootId, sessionId),
        queryFn: async () => {
            const res = await fractalApi.getSession(rootId, sessionId);
            return res.data;
        },
        enabled: isReady,
    });
}

/** A session's goal hierarchy and evidence (the session page's goals pane), shared by key. */
export function useSessionGoalsView(rootId, sessionId) {
    return useQuery({
        queryKey: queryKeys.sessionGoalsView(rootId, sessionId),
        queryFn: async () => (await fractalApi.getSessionGoalsView(rootId, sessionId)).data || null,
        enabled: Boolean(rootId && sessionId),
    });
}

export function useSessionNotes(rootId, sessionId) {
    const isReady = Boolean(rootId && sessionId);

    const { data: notes = [], isLoading, error } = useQuery({
        queryKey: queryKeys.sessionNotes(rootId, sessionId),
        queryFn: async () => {
            const res = await fractalApi.getSessionNotes(rootId, sessionId);
            return res.data || [];
        },
        enabled: isReady,
        staleTime: 2 * 60 * 1000,
    });

    return { notes, isLoading, error };
}
