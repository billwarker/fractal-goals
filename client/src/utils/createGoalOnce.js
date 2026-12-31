import { fractalApi } from './api';

/**
 * Create a goal under the id its draft chose. When an earlier try did reach the server but its answer
 * was lost, the retry gets that goal back (marked `_alreadyCreated`) rather than an error or a second goal.
 */
export async function createGoalOnce(rootId, payload) {
    try {
        return (await fractalApi.createGoal(rootId, payload)).data;
    } catch (error) {
        const refusal = error?.response?.data;
        if (!payload?.id || refusal?.code !== 'client_id_taken' || !refusal.already_created) throw error;
        const saved = (await fractalApi.getGoal(rootId, payload.id)).data;
        return { ...saved, _alreadyCreated: true };
    }
}
