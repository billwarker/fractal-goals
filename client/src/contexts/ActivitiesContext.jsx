import React, { createContext, useContext, useMemo } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { fractalApi } from '../utils/api';
import { formatError, withNotify } from '../utils/mutationNotify';
import { useOutbox } from '../offline/OutboxContext';
import { loadRecordOps, shouldQueueRecord } from '../offline/recordQueue';
import { queryKeys } from '../hooks/queryKeys';
import { logError } from '../utils/logger';
import { invalidateGoalActivityReadModels, invalidateOnboardingProgress } from '../utils/queryInvalidation';

const ActivitiesContext = createContext();

export function ActivitiesProvider({ children }) {
    const queryClient = useQueryClient();
    const outbox = useOutbox();

    const createActivity = useMemo(() => withNotify(
        async (rootId, activityData) => {
            if (shouldQueueRecord(outbox, rootId)) {
                const ops = await loadRecordOps();
                return ops.queueActivityCreate(outbox, rootId, activityData);
            }
            const res = await fractalApi.createActivity(rootId, activityData);
            const created = res.data;

            queryClient.setQueryData(queryKeys.activities(rootId), (prev = []) => {
                const next = Array.isArray(prev) ? [...prev] : [];
                if (!created?.id || next.some((item) => item.id === created.id)) return next;
                next.push(created);
                return next;
            });
            // A new activity in a linked group, or linked to goals, joins those goals' lists and their ancestors'.
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);
            await invalidateOnboardingProgress(queryClient, queryKeys);
            return created;
        },
        {
            success: (created) => `Created activity "${created?.name || 'Untitled'}"`,
            error: 'Failed to create activity',
            onError: (err) => {
                logError('Failed to create activity:', err);
            },
        },
    ), [outbox, queryClient]);

    const updateActivity = useMemo(() => withNotify(
        async (rootId, activityId, updates) => {
            const res = await fractalApi.updateActivity(rootId, activityId, updates);
            const updated = res.data;

            queryClient.setQueryData(queryKeys.activities(rootId), (prev = []) => {
                if (!Array.isArray(prev)) return prev;
                return prev.map((item) => item.id === activityId ? { ...item, ...updated } : item);
            });
            await queryClient.invalidateQueries({ queryKey: queryKeys.sessionRoot(rootId) });
            await queryClient.invalidateQueries({ queryKey: queryKeys.sessionActivitiesRoot(rootId) });
            // Moving an activity between groups, or changing its goals, moves it between goals' lists.
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);
            await invalidateOnboardingProgress(queryClient, queryKeys);
            return updated;
        },
        {
            success: (updated, _rootId, _activityId, _updates, options = {}) => {
                if (options?.action === 'regroup') {
                    return `Moved "${updated?.name || 'Untitled'}" to ${options?.groupName || 'Ungrouped'}`;
                }
                return `Updated activity "${updated?.name || 'Untitled'}"`;
            },
            error: 'Failed to update activity',
            onError: (err) => {
                logError('Failed to update activity:', err);
            },
        },
    ), [queryClient]);

    const deleteActivity = useMemo(() => withNotify(
        async (rootId, activityId) => {
            const currentActivities = queryClient.getQueryData(queryKeys.activities(rootId));
            const deletedActivity = Array.isArray(currentActivities)
                ? currentActivities.find((item) => item.id === activityId)
                : null;

            await fractalApi.deleteActivity(rootId, activityId);

            queryClient.setQueryData(queryKeys.activities(rootId), (prev = []) => {
                if (!Array.isArray(prev)) return prev;
                return prev.filter((item) => item.id !== activityId);
            });
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);
            await invalidateOnboardingProgress(queryClient, queryKeys);
            return deletedActivity;
        },
        {
            success: (deletedActivity) => `Deleted activity "${deletedActivity?.name || 'Untitled'}"`,
            error: 'Failed to delete activity',
            onError: (err) => {
                logError('Failed to delete activity:', err);
            },
        },
    ), [queryClient]);

    const createActivityGroup = useMemo(() => withNotify(
        async (rootId, data) => {
            const res = await fractalApi.createActivityGroup(rootId, data);
            const created = res.data;

            queryClient.setQueryData(queryKeys.activityGroups(rootId), (prev = []) => {
                const next = Array.isArray(prev) ? [...prev] : [];
                if (!created?.id || next.some((item) => item.id === created.id)) return next;
                next.push(created);
                return next;
            });

            return created;
        },
        {
            success: (created) => `Created group "${created?.name || 'Untitled'}"`,
            error: 'Failed to create group',
            onError: (err) => {
                logError('Failed to create activity group:', err);
            },
        },
    ), [queryClient]);

    const updateActivityGroup = useMemo(() => withNotify(
        async (rootId, groupId, data) => {
            const res = await fractalApi.updateActivityGroup(rootId, groupId, data);
            const updated = res.data;

            queryClient.setQueryData(queryKeys.activityGroups(rootId), (prev = []) => {
                if (!Array.isArray(prev)) return prev;
                return prev.map((item) => item.id === groupId ? { ...item, ...updated } : item);
            });
            // Moving a group under another moves its activities into goals linked to the new parent.
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);

            return updated;
        },
        {
            success: (updated) => `Updated group "${updated?.name || 'Untitled'}"`,
            error: 'Failed to update group',
            onError: (err) => {
                logError('Failed to update activity group:', err);
            },
        },
    ), [queryClient]);

    const setActivityGroupGoals = useMemo(() => withNotify(
        async (rootId, groupId, goalIds) => {
            const res = await fractalApi.setActivityGroupGoals(rootId, groupId, goalIds);
            const updated = res.data;
            // The goals' payloads and catalogs change with their groups.
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);

            if (updated?.id) {
                queryClient.setQueryData(queryKeys.activityGroups(rootId), (prev = []) => {
                    if (!Array.isArray(prev)) return prev;
                    return prev.map((item) => item.id === groupId ? { ...item, ...updated } : item);
                });
            } else {
                await queryClient.invalidateQueries({ queryKey: queryKeys.activityGroups(rootId) });
            }

            return updated;
        },
        {
            success: null,
            error: (err) => `Failed to update group goals: ${formatError(err)}`,
            onError: (err) => {
                logError('Failed to set activity group goals:', err);
            },
        },
    ), [queryClient]);

    const deleteActivityGroup = useMemo(() => withNotify(
        async (rootId, groupId) => {
            await fractalApi.deleteActivityGroup(rootId, groupId);

            queryClient.setQueryData(queryKeys.activityGroups(rootId), (prev = []) => {
                if (!Array.isArray(prev)) return prev;
                return prev.filter((item) => item.id !== groupId);
            });

            await queryClient.invalidateQueries({ queryKey: queryKeys.activities(rootId) });
            await queryClient.invalidateQueries({ queryKey: ['circuits', rootId] });
            await invalidateGoalActivityReadModels(queryClient, rootId, queryKeys);
        },
        {
            success: 'Deleted group',
            error: 'Failed to delete group',
            onError: (err) => {
                logError('Failed to delete activity group:', err);
            },
        },
    ), [queryClient]);

    const reorderActivityGroups = useMemo(() => withNotify(
        async (rootId, groupIds) => {
            await fractalApi.reorderActivityGroups(rootId, groupIds);
            await queryClient.invalidateQueries({ queryKey: queryKeys.activityGroups(rootId) });
        },
        {
            success: null,
            error: 'Failed to reorder groups',
            onError: (err) => {
                logError('Failed to reorder activity groups:', err);
            },
        },
    ), [queryClient]);

    const value = useMemo(() => ({
        createActivity,
        updateActivity,
        deleteActivity,
        createActivityGroup,
        updateActivityGroup,
        deleteActivityGroup,
        reorderActivityGroups,
        setActivityGroupGoals,
    }), [
        createActivity,
        updateActivity,
        deleteActivity,
        createActivityGroup,
        updateActivityGroup,
        deleteActivityGroup,
        reorderActivityGroups,
        setActivityGroupGoals,
    ]);

    return (
        <ActivitiesContext.Provider value={value}>
            {children}
        </ActivitiesContext.Provider>
    );
}

export function useActivities() {
    const context = useContext(ActivitiesContext);
    if (!context) {
        throw new Error('useActivities must be used within an ActivitiesProvider');
    }
    return context;
}

export function useOptionalActivities() {
    return useContext(ActivitiesContext);
}

export default ActivitiesContext;
