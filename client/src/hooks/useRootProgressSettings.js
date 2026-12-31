import { useMutation, useQueryClient } from '@tanstack/react-query';
import { fractalApi } from '../utils/api';
import { queryKeys } from './queryKeys';
import { useFractalTree } from './useGoalQueries';
import { getActiveGoalWindowDaysFromSettings } from './useFlowTreeMetrics';

/**
 * Read and write progress_settings for the active root goal.
 *
 * progressSettings shape: { enabled: bool }
 * null means "use defaults" (enabled=true).
 */
export function useRootProgressSettings(rootId, { enabled = true } = {}) {
    const queryClient = useQueryClient();
    const { data: tree } = useFractalTree(rootId, { enabled: enabled && Boolean(rootId) });

    // The fractal tree root is the top-level goal object
    const progressSettings = tree?.attributes?.progress_settings ?? null;

    const mutation = useMutation({
        mutationFn: async (newSettings) => {
            const res = await fractalApi.updateGoal(rootId, rootId, {
                progress_settings: newSettings,
            });
            return res.data;
        },
        onSuccess: (updatedGoal) => {
            if (updatedGoal) {
                queryClient.setQueryData(queryKeys.fractalTree(rootId), (old) => {
                    if (!old) return old;
                    return {
                        ...old,
                        attributes: {
                            ...old.attributes,
                            progress_settings: 'attributes' in updatedGoal
                                ? updatedGoal.attributes?.progress_settings
                                : old.attributes?.progress_settings,
                        },
                    };
                });
            }
            queryClient.invalidateQueries({ queryKey: queryKeys.fractalTree(rootId) });
            queryClient.invalidateQueries({ queryKey: queryKeys.sessionsEvidenceGoalsRoot(rootId) });
            queryClient.invalidateQueries({ queryKey: queryKeys.sessionsFlowtreeMetricsRoot(rootId) });
            // The FlowTree's time split follows the same window.
            queryClient.invalidateQueries({ queryKey: queryKeys.goalTimeStatsRoot(rootId) });
        },
    });

    return {
        progressSettings,
        activeGoalWindowDays: getActiveGoalWindowDaysFromSettings(progressSettings),
        updateProgressSettings: (settings) => mutation.mutateAsync(settings),
        isUpdating: mutation.isPending,
    };
}
