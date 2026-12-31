import { QueryClient } from '@tanstack/react-query';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import { createGoalOnce } from '../createGoalOnce';
import { showGoalDeletedToast } from '../goalDeleteUndo';

const { api, notify, showActionToast } = vi.hoisted(() => ({
    api: { restoreGoalDeletion: vi.fn(), createGoal: vi.fn(), getGoal: vi.fn() },
    notify: { success: vi.fn(), error: vi.fn(), warning: vi.fn() },
    showActionToast: vi.fn(),
}));
vi.mock('../api', () => ({ fractalApi: api }));
vi.mock('../notify', () => ({ default: notify }));
vi.mock('../../components/atoms/ActionToast', () => ({ showActionToast }));

const show = (deletion) => {
    showGoalDeletedToast({ queryClient: new QueryClient(), rootId: 'r', name: 'Branch', deletion });
    return showActionToast.mock.calls.at(-1)?.[0];
};

describe('goal delete undo', () => {
    beforeEach(() => vi.clearAllMocks());

    it('names what went, and a parent now ready to complete', () => {
        const toast = show({ deletion_id: 'd', deleted_goal_count: 3, parent_ready_to_complete: { id: 'p', name: 'Parent' } });
        expect(toast.message).toBe('“Branch” and the 2 goals under it deleted');
        expect(toast.details).toEqual([expect.stringContaining('“Parent”')]);
        expect(toast.actionLabel).toBe('Undo');
    });

    it('restores that deletion, and says when its sequence moved on', async () => {
        const toast = show({ deletion_id: 'd', deleted_goal_count: 1 });
        api.restoreGoalDeletion.mockResolvedValueOnce({ data: { sequence_restored: true } });
        await toast.onAction();
        expect(api.restoreGoalDeletion).toHaveBeenCalledWith('r', 'd');
        expect(notify.success).toHaveBeenCalledWith('“Branch” restored');
        api.restoreGoalDeletion.mockResolvedValueOnce({ data: { sequence_restored: false } });
        await toast.onAction();
        expect(notify.warning).toHaveBeenCalledWith(expect.stringContaining('not in its sequence'));
    });

    it('says why a goal could not be restored', async () => {
        api.restoreGoalDeletion.mockRejectedValueOnce(Object.assign(new Error('x'), { response: { status: 409, data: { error: 'Its parent was deleted' } } }));
        await show({ deletion_id: 'd' }).onAction();
        expect(notify.error).toHaveBeenCalledWith('Couldn’t restore “Branch”: Its parent was deleted');
    });
});

describe('createGoalOnce', () => {
    const taken = (alreadyCreated) => Object.assign(new Error('409'), { response: { status: 409, data: { code: 'client_id_taken', already_created: alreadyCreated } } });

    it('returns the goal an earlier try made', async () => {
        api.createGoal.mockRejectedValueOnce(taken(true));
        api.getGoal.mockResolvedValueOnce({ data: { id: 'g', name: 'Saved' } });
        await expect(createGoalOnce('r', { id: 'g' })).resolves.toEqual({ id: 'g', name: 'Saved', _alreadyCreated: true });
    });

    it('passes on every other refusal', async () => {
        api.createGoal.mockRejectedValueOnce(taken(false));
        await expect(createGoalOnce('r', { id: 'g' })).rejects.toThrow('409');
        expect(api.getGoal).not.toHaveBeenCalled();
    });
});
