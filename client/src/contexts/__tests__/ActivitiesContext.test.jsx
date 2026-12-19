import React from 'react';
import { act, renderHook } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { queryKeys } from '../../hooks/queryKeys';
import { ActivitiesProvider, useActivities } from '../ActivitiesContext';

const {
    createActivity,
    updateActivity,
    createActivityGroup,
    updateActivityGroup,
    deleteActivityGroup,
    reorderActivityGroups,
    setActivityGroupGoals,
    notify,
} = vi.hoisted(() => ({
    createActivity: vi.fn(),
    updateActivity: vi.fn(),
    createActivityGroup: vi.fn(),
    updateActivityGroup: vi.fn(),
    deleteActivityGroup: vi.fn(),
    reorderActivityGroups: vi.fn(),
    setActivityGroupGoals: vi.fn(),
    notify: {
        success: vi.fn(),
        error: vi.fn(),
    },
}));

vi.mock('../../utils/api', () => ({
    fractalApi: {
        createActivity: (...args) => createActivity(...args),
        updateActivity: (...args) => updateActivity(...args),
        createActivityGroup: (...args) => createActivityGroup(...args),
        updateActivityGroup: (...args) => updateActivityGroup(...args),
        deleteActivityGroup: (...args) => deleteActivityGroup(...args),
        reorderActivityGroups: (...args) => reorderActivityGroups(...args),
        setActivityGroupGoals: (...args) => setActivityGroupGoals(...args),
    },
}));

vi.mock('../../utils/notify', () => ({
    default: notify,
}));

function createWrapper(queryClient) {
    return function Wrapper({ children }) {
        return (
            <QueryClientProvider client={queryClient}>
                <ActivitiesProvider>{children}</ActivitiesProvider>
            </QueryClientProvider>
        );
    };
}

describe('ActivitiesContext', () => {
    let consoleErrorSpy;

    beforeEach(() => {
        vi.clearAllMocks();
        consoleErrorSpy = vi.spyOn(console, 'error').mockImplementation(() => {});
    });

    afterEach(() => {
        consoleErrorSpy.mockRestore();
    });

    it('refreshes server-derived onboarding progress after activity creation', async () => {
        const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
        const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
        createActivity.mockResolvedValueOnce({ data: { id: 'activity-1', name: 'Strength' } });
        const { result } = renderHook(() => useActivities(), { wrapper: createWrapper(queryClient) });

        await act(async () => {
            await result.current.createActivity('root-1', { name: 'Strength', metrics: [{ name: 'Reps' }] });
        });

        expect(invalidateSpy).toHaveBeenCalledWith(expect.objectContaining({
            queryKey: queryKeys.onboardingRoot(),
            predicate: expect.any(Function),
        }));
    });

    it('shows activity group create/update/delete success and error toasts', async () => {
        const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
        createActivityGroup.mockResolvedValueOnce({ data: { id: 'group-1', name: 'Strength' } });
        updateActivityGroup.mockResolvedValueOnce({ data: { id: 'group-1', name: 'Strength 2' } });
        deleteActivityGroup.mockResolvedValueOnce({ data: { ok: true } });
        createActivityGroup.mockRejectedValueOnce(new Error('Create failed'));
        updateActivityGroup.mockRejectedValueOnce(new Error('Update failed'));
        deleteActivityGroup.mockRejectedValueOnce(new Error('Delete failed'));

        const { result } = renderHook(() => useActivities(), {
            wrapper: createWrapper(queryClient),
        });

        await act(async () => {
            await result.current.createActivityGroup('root-1', { name: 'Strength' });
            await result.current.updateActivityGroup('root-1', 'group-1', { name: 'Strength 2' });
            await result.current.deleteActivityGroup('root-1', 'group-1');
        });

        await expect(result.current.createActivityGroup('root-1', { name: 'Strength' })).rejects.toThrow('Create failed');
        await expect(result.current.updateActivityGroup('root-1', 'group-1', { name: 'Strength 2' })).rejects.toThrow('Update failed');
        await expect(result.current.deleteActivityGroup('root-1', 'group-1')).rejects.toThrow('Delete failed');

        expect(notify.success).toHaveBeenCalledWith('Created group "Strength"');
        expect(notify.success).toHaveBeenCalledWith('Updated group "Strength 2"');
        expect(notify.success).toHaveBeenCalledWith('Deleted group');
        expect(notify.error).toHaveBeenCalledWith('Failed to create group: Create failed');
        expect(notify.error).toHaveBeenCalledWith('Failed to update group: Update failed');
        expect(notify.error).toHaveBeenCalledWith('Failed to delete group: Delete failed');
    });

    it('keeps reorder and set-goals success silent while surfacing errors', async () => {
        const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
        reorderActivityGroups.mockResolvedValueOnce({ data: { ok: true } });
        setActivityGroupGoals.mockResolvedValueOnce({ data: { id: 'group-1', goal_ids: ['goal-1'] } });
        reorderActivityGroups.mockRejectedValueOnce(new Error('Reorder failed'));
        setActivityGroupGoals.mockRejectedValueOnce(new Error('Set goals failed'));

        const { result } = renderHook(() => useActivities(), {
            wrapper: createWrapper(queryClient),
        });

        await act(async () => {
            await result.current.reorderActivityGroups('root-1', ['group-1']);
            await result.current.setActivityGroupGoals('root-1', 'group-1', ['goal-1']);
        });

        expect(notify.success).not.toHaveBeenCalled();

        await expect(result.current.reorderActivityGroups('root-1', ['group-1'])).rejects.toThrow('Reorder failed');
        await expect(result.current.setActivityGroupGoals('root-1', 'group-1', ['goal-1'])).rejects.toThrow('Set goals failed');

        expect(notify.error).toHaveBeenCalledWith('Failed to reorder groups: Reorder failed');
        expect(notify.error).toHaveBeenCalledWith('Failed to update group goals: Set goals failed');
    });

    it('invalidates session goal views when updating activity goal associations', async () => {
        const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
        const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
        queryClient.setQueryData(queryKeys.sessionGoalsView('root-1', 'session-1'), { stale: true });
        queryClient.setQueryData(queryKeys.fractalTree('root-1'), { stale: true });
        updateActivity.mockResolvedValueOnce({
            data: {
                id: 'activity-1',
                name: 'Full Front Lever Hold',
                associated_goal_ids: ['goal-front-lever'],
            },
        });

        const { result } = renderHook(() => useActivities(), {
            wrapper: createWrapper(queryClient),
        });

        await act(async () => {
            await result.current.updateActivity('root-1', 'activity-1', {
                associated_goal_ids: ['goal-front-lever'],
            });
        });

        expect(invalidateSpy).toHaveBeenCalledWith({ queryKey: queryKeys.sessionGoalsViewRoot('root-1') });
        expect(invalidateSpy).toHaveBeenCalledWith({ queryKey: queryKeys.fractalTree('root-1') });
    });
    it('refreshes every goal\'s activity list after any activity or group change, since lists roll up to ancestors', async () => {
        const mutations = [
            ['createActivity', () => createActivity.mockResolvedValueOnce({ data: { id: 'a-1', name: 'Pike Push Ups', group_id: 'g-1' } }), (api) => api.createActivity('root-1', { name: 'Pike Push Ups' })],
            ['updateActivity', () => updateActivity.mockResolvedValueOnce({ data: { id: 'a-1', name: 'Pike Push Ups', group_id: 'g-2' } }), (api) => api.updateActivity('root-1', 'a-1', { group_id: 'g-2' })],
            ['updateActivityGroup', () => updateActivityGroup.mockResolvedValueOnce({ data: { id: 'g-1', name: 'Horizontal', parent_id: 'g-0' } }), (api) => api.updateActivityGroup('root-1', 'g-1', { parent_id: 'g-0' })],
            ['deleteActivityGroup', () => deleteActivityGroup.mockResolvedValueOnce({ data: {} }), (api) => api.deleteActivityGroup('root-1', 'g-1')],
            ['setActivityGroupGoals', () => setActivityGroupGoals.mockResolvedValueOnce({ data: { id: 'g-1' } }), (api) => api.setActivityGroupGoals('root-1', 'g-1', ['goal-1'])],
        ];
        for (const [name, arrange, act_] of mutations) {
            const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } });
            const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
            arrange();
            const { result } = renderHook(() => useActivities(), { wrapper: createWrapper(queryClient) });
            await act(async () => { await act_(result.current); });
            expect(invalidateSpy, name).toHaveBeenCalledWith({ queryKey: queryKeys.goalActivitiesRoot('root-1') });
            expect(invalidateSpy, name).toHaveBeenCalledWith({ queryKey: queryKeys.goalTimelinesRoot('root-1') });
        }
    });
});
