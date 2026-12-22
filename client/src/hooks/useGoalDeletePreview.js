import { useQuery } from '@tanstack/react-query';

import { fractalApi } from '../utils/api';
import { queryKeys } from './queryKeys';

/** What deleting a goal takes with it, counted by the server: the cached tree may be filtered or stale. */
export function useGoalDeletePreview(rootId, goalId) {
    return useQuery({
        queryKey: queryKeys.goalDeletePreview(rootId, goalId),
        queryFn: async () => (await fractalApi.getGoalDeletePreview(rootId, goalId)).data,
        enabled: Boolean(rootId && goalId),
        staleTime: 0,
        gcTime: 0,
    });
}
