import { act, renderHook } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import { DRAFT_NEW_GOAL_ID } from '../../components/flowTree/flowTreeTreeUtils';
import useGoalCreateFlow from '../useGoalCreateFlow';

const { notify } = vi.hoisted(() => ({ notify: { success: vi.fn(), error: vi.fn(), warning: vi.fn() } }));
vi.mock('../../utils/notify', () => ({ default: notify }));

const parentGoal = { id: 'p', name: 'Parent', type: 'MidTermGoal', children: [{ id: 'c1' }, { id: 'c2' }] };
const wrapper = ({ children }) => <QueryClientProvider client={new QueryClient()}>{children}</QueryClientProvider>;

function options(overrides = {}) {
    const startingValues = { name: '', description: '', deadline: '', startedAt: '', completionCondition: 'manual', conditionDraft: null, inheritParentActivities: false };
    return {
        mode: 'create', rootId: 'r', parentGoal, parentLevel: {}, treeData: parentGoal, goalType: 'ShortTermGoal', levelConfig: {},
        conditionActivity: null, setConditionErrors: vi.fn(), setCompletionCondition: vi.fn(), setSelectedChildType: vi.fn(),
        associatedActivities: [], associatedActivityGroups: [], initialActivities: [], initialActivityGroups: [],
        draftSequence: null, isDefaultDeadline: () => false, onCreate: vi.fn(async (payload) => ({ id: payload.id, name: payload.name })),
        onClose: vi.fn(), contentScrollRef: { current: null }, ...overrides,
        form: { ...startingValues, name: 'Run 5k', trackActivities: true, startingValues, ...overrides.form },
    };
}
const start = (overrides) => {
    const props = options(overrides);
    return { props, ...renderHook((current) => useGoalCreateFlow(current), { initialProps: props, wrapper }) };
};
const refusal = (status, data) => Object.assign(new Error('Refused'), { response: { status, data } });

describe('useGoalCreateFlow', () => {
    beforeEach(() => vi.clearAllMocks());

    it('sends the goal, its direct links and its sequence in one request', async () => {
        const { props, result } = start({
            associatedActivities: [{ id: 'a' }, { id: 'inherited', has_direct_association: false }],
            associatedActivityGroups: [{ id: 'g' }],
            draftSequence: { trackId: 't', stepIds: ['s1', DRAFT_NEW_GOAL_ID] },
        });
        await act(() => result.current.submit());
        expect(props.onCreate).toHaveBeenCalledTimes(1);
        const payload = props.onCreate.mock.calls[0][0];
        expect(payload.id).toMatch(/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
        expect(payload).toMatchObject({
            name: 'Run 5k', parent_id: 'p', activity_ids: ['a'], group_ids: ['g'],
            sequence: { track_id: 't', goal_ids: ['s1', payload.id] },
        });
        expect(notify.success).toHaveBeenCalledTimes(1);
        expect(notify.success).toHaveBeenCalledWith('Goal created: Run 5k');
    });

    it('makes one goal from two quick taps', async () => {
        let finish;
        const { props, result } = start({ onCreate: vi.fn(() => new Promise((resolve) => { finish = resolve; })) });
        act(() => { result.current.submit(); result.current.submit(); });
        expect(props.onCreate).toHaveBeenCalledTimes(1);
        expect(result.current.isCreating).toBe(true);
        act(() => result.current.requestClose());
        expect(props.onClose).not.toHaveBeenCalled();
        await act(async () => finish({ id: 'x', name: 'Run 5k' }));
        expect(result.current.isCreating).toBe(false);
    });

    it('retries under the same id, and starts a new one after success', async () => {
        const onCreate = vi.fn().mockRejectedValueOnce(Object.assign(new Error('Network Error'), { code: 'ERR_NETWORK' }))
            .mockResolvedValue({ id: 'saved', name: 'Run 5k' });
        const { result } = start({ onCreate });
        await act(() => result.current.submit());
        expect(result.current.errors.general).toContain('won’t make a second goal');
        await act(() => result.current.submit());
        await act(() => result.current.submit());
        const ids = onCreate.mock.calls.map(([payload]) => payload.id);
        expect(ids[0]).toBe(ids[1]);
        expect(ids[2]).not.toBe(ids[1]);
    });

    it('says when an earlier try saved the goal without the changes made since', async () => {
        const onCreate = vi.fn().mockRejectedValueOnce(Object.assign(new Error('Network Error'), { code: 'ERR_NETWORK' }))
            .mockResolvedValue({ id: 'saved', name: 'Run 5k', _alreadyCreated: true });
        const { props, rerender, result } = start({ onCreate });
        await act(() => result.current.submit());
        rerender({ ...props, form: { ...props.form, description: 'Added later' } });
        await act(() => result.current.submit());
        expect(notify.warning).toHaveBeenCalledWith(expect.stringContaining('already created'));
        expect(notify.success).not.toHaveBeenCalled();
    });

    it.each([
        [{ error: 'Bad links', field: 'activity_ids' }, 1],
        [{ error: 'Bad rule', field: 'condition' }, 2],
        [{ error: 'Validation failed', details: [{ field: 'sequence.goal_ids', message: 'Too few' }] }, 3],
    ])('opens the step the server refused: %j', async (data, step) => {
        const { result } = start({ onCreate: vi.fn().mockRejectedValue(refusal(400, data)) });
        await act(() => result.current.submit());
        expect(result.current.step).toBe(step);
        expect([...result.current.errorSteps]).toEqual([step]);
        expect(Object.values(result.current.errors)).toHaveLength(1);
        // Said in the form alone: a toast would cover a phone's Create button.
        expect(notify.error).not.toHaveBeenCalled();
    });

    it('stops at a missing name or required description, and clears the error once it is typed', async () => {
        const { props, rerender, result } = start({ form: { name: ' ' }, levelConfig: { description_required: true } });
        act(() => result.current.goToStep(3));
        expect(result.current.step).toBe(0);
        expect(result.current.errors).toEqual({ name: 'Goal Name is required', description: 'This level needs a description' });
        expect(result.current.focusRequest.field).toBe('name');
        await act(() => result.current.submit());
        expect(props.onCreate).not.toHaveBeenCalled();
        rerender({ ...props, form: { ...props.form, name: 'Now named' } });
        expect(result.current.errors.name).toBeUndefined();
    });

    it('says up front that the parent is full', async () => {
        const { props, result } = start({ parentLevel: { max_children: 2 } });
        expect(result.current.capacityMessage).toContain('already has 2 child goals');
        await act(() => result.current.submit());
        expect(props.onCreate).not.toHaveBeenCalled();
    });

    it('resets what a new level rules out, and says so', () => {
        const { props, result } = start({
            form: { completionCondition: 'children' }, draftSequence: { stepIds: ['s', DRAFT_NEW_GOAL_ID] },
        });
        act(() => result.current.setNextAction('child'));
        act(() => result.current.changeLevel('ImmediateGoal'));
        expect(props.setCompletionCondition).toHaveBeenCalledWith('manual');
        expect(result.current.nextAction).toBe('done');
        expect(result.current.levelNote).toMatch(/manual again.*sequence was cleared/);
    });

    it('closes an untouched form at once, and asks before losing a changed one', () => {
        const untouched = start({ form: { name: '', deadline: '2027-03-01' }, isDefaultDeadline: () => true });
        act(() => untouched.result.current.requestClose());
        expect(untouched.props.onClose).toHaveBeenCalled();
        untouched.unmount();

        const changed = start();
        act(() => { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })); });
        expect(changed.props.onClose).not.toHaveBeenCalled();
        expect(changed.result.current.discard.isOpen).toBe(true);
        act(() => changed.result.current.discard.onConfirm());
        expect(changed.props.onClose).toHaveBeenCalled();
    });
});
