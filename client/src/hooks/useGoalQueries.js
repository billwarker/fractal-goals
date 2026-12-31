import { useQuery } from '@tanstack/react-query';
import { fractalApi } from '../utils/api';
import { queryKeys } from './queryKeys';

export function useRootGoal(rootId, options = {}) {
    const isReady = Boolean(rootId);
    const enabled = options.enabled ?? true;
    const staleTime = options.staleTime ?? 5 * 60 * 1000;

    return useQuery({
        queryKey: queryKeys.rootGoal(rootId),
        queryFn: async () => {
            const res = await fractalApi.getGoal(rootId, rootId, { includeChildren: false });
            return res.data || null;
        },
        enabled: isReady && enabled,
        staleTime,
    });
}

export function useFractalTree(rootId, options = {}) {
    const isReady = Boolean(rootId);
    const enabled = options.enabled ?? true;
    const staleTime = options.staleTime ?? 5 * 60 * 1000;

    return useQuery({
        queryKey: queryKeys.fractalTree(rootId),
        queryFn: async () => {
            const res = await fractalApi.getGoals(rootId);
            return res.data;
        },
        enabled: isReady && enabled,
        staleTime,
    });
}

export function useGoalActivities(rootId, goalId) {
    const isReady = Boolean(rootId && goalId);

    return useQuery({
        queryKey: queryKeys.goalActivities(rootId, goalId),
        queryFn: async () => {
            const res = await fractalApi.getGoalActivities(rootId, goalId);
            return res.data || [];
        },
        enabled: isReady,
        staleTime: 5 * 60 * 1000,
    });
}

/**
 * Goal Details' "Logged one-off": activities reaching the goal only through one-off links on it or a
 * descendant, with their sources. Never part of the catalog `useGoalActivities` returns.
 */
export function useGoalOneOffActivities(rootId, goalId) {
    return useQuery({
        queryKey: queryKeys.goalOneOffActivities(rootId, goalId),
        queryFn: async () => {
            const res = await fractalApi.getGoalActivities(rootId, goalId, { includeOneOff: true });
            return (res.data || []).filter((activity) => activity.one_off_only);
        },
        enabled: Boolean(rootId && goalId),
        staleTime: 5 * 60 * 1000,
    });
}

/** Definitions with instances linked one-off to the goal or a descendant: execution evidence, not catalog. */
export function useGoalInstanceLinkedActivities(rootId, goalId) {
    return useQuery({
        queryKey: queryKeys.goalInstanceLinkedActivities(rootId, goalId),
        queryFn: async () => {
            const res = await fractalApi.getGoalInstanceLinkedActivities(rootId, goalId);
            return res.data?.activities || [];
        },
        enabled: Boolean(rootId && goalId),
        staleTime: 5 * 60 * 1000,
    });
}

export function useGoalAssociations(rootId, goalId) {
    const isReady = Boolean(rootId && goalId);

    const { data: activities = [], isLoading: isLoadingActivities } = useGoalActivities(rootId, goalId);

    const { data: groups = [], isLoading: isLoadingGroups } = useQuery({
        queryKey: queryKeys.goalActivityGroups(rootId, goalId),
        queryFn: async () => {
            const res = await fractalApi.getGoalActivityGroups(rootId, goalId);
            return res.data || [];
        },
        enabled: isReady,
        staleTime: 5 * 60 * 1000,
    });

    return {
        activities,
        groups,
        isLoading: isLoadingActivities || isLoadingGroups,
    };
}

export function useGoalsForSelection(rootId, options = {}) {
    const isReady = Boolean(rootId);
    const enabled = options.enabled ?? true;
    const staleTime = options.staleTime ?? 5 * 60 * 1000;

    const { data: goals = [], isLoading, error } = useQuery({
        queryKey: queryKeys.goalsForSelection(rootId),
        queryFn: async () => {
            const res = await fractalApi.getGoalsForSelection(rootId);
            return res.data || [];
        },
        enabled: isReady && enabled,
        staleTime,
    });

    return { goals, isLoading, error };
}
