import { showActionToast } from '../components/atoms/ActionToast';
import { queryKeys } from '../hooks/queryKeys';
import { fractalApi } from './api';
import { refreshGoalReadModels } from './goalTreeCache';
import { formatError } from './mutationNotify';
import notify from './notify';
import { invalidateNotesAfterDelete, invalidateOnboardingProgress } from './queryInvalidation';

/** Every view a deleted (or restored) goal, its descendants and their notes appear in. */
export function refreshAfterGoalDeletion(queryClient, rootId) {
    invalidateNotesAfterDelete(queryClient, rootId, queryKeys);
    queryClient.invalidateQueries({ queryKey: queryKeys.sessionRoot(rootId) });
    queryClient.invalidateQueries({ queryKey: queryKeys.sessionActivitiesRoot(rootId) });
    queryClient.invalidateQueries({ queryKey: queryKeys.activities(rootId) });
    return Promise.all([
        refreshGoalReadModels(queryClient, queryKeys, rootId),
        invalidateOnboardingProgress(queryClient, queryKeys),
    ]);
}

async function restore(queryClient, rootId, deletionId, name) {
    try {
        const { data } = await fractalApi.restoreGoalDeletion(rootId, deletionId);
        void refreshAfterGoalDeletion(queryClient, rootId);
        if (data?.sequence_restored === false) {
            notify.warning(`“${name}” is back, but not in its sequence, which has changed since.`);
        } else {
            notify.success(`“${name}” restored`);
        }
    } catch (error) {
        notify.error(`Couldn’t restore “${name}”: ${formatError(error)}`);
    }
}

/** Says a goal was deleted, with Undo. `deletion` is the server's answer to the delete. */
export function showGoalDeletedToast({ queryClient, rootId, name = 'Goal', deletion }) {
    if (!deletion?.deletion_id) {
        notify.success(`“${name}” deleted`);
        return;
    }
    const under = (deletion.deleted_goal_count || 1) - 1;
    const parent = deletion.parent_ready_to_complete;
    showActionToast({
        id: `goal-deleted-${deletion.deletion_id}`,
        duration: 12000,
        message: `“${name}”${under > 0 ? ` and the ${under} ${under === 1 ? 'goal' : 'goals'} under it` : ''} deleted`,
        details: parent ? [`Every child goal left in “${parent.name}” is done, so it’s ready to complete.`] : [],
        actionLabel: 'Undo',
        onAction: () => restore(queryClient, rootId, deletion.deletion_id, name),
    });
}
