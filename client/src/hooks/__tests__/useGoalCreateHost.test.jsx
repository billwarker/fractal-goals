import { act, renderHook } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';

import useGoalCreateHost from '../useGoalCreateHost';

const parent = { id: 'p', type: 'MidTermGoal' };
const other = { id: 'o', type: 'MidTermGoal' };
const host = (viewingGoal = null) => {
    const showGoalDetails = vi.fn();
    const onNotAllowed = vi.fn();
    return { showGoalDetails, onNotAllowed, ...renderHook(() => useGoalCreateHost({ viewingGoal, showGoalDetails, onNotAllowed })) };
};

describe('useGoalCreateHost', () => {
    it('goes back to the details it was started from on cancel', () => {
        const { result, showGoalDetails } = host(parent);
        act(() => result.current.start(parent));
        expect(result.current.parentId).toBe('p');
        act(() => result.current.cancel());
        expect(result.current.isOpen).toBe(false);
        expect(showGoalDetails).toHaveBeenCalledWith(parent);
    });

    it('just closes when it was started from the tree', () => {
        const { result, showGoalDetails } = host(null);
        act(() => result.current.start(parent));
        act(() => result.current.cancel());
        expect(showGoalDetails).not.toHaveBeenCalled();
    });

    it('asks before another goal\'s + replaces a changed form', () => {
        const { result } = host();
        act(() => result.current.start(parent));
        act(() => result.current.formProps.onDirtyChange(true));
        act(() => result.current.start(other));
        expect(result.current.parentId).toBe('p');
        expect(result.current.replacePrompt.isOpen).toBe(true);
        act(() => { result.current.replacePrompt.onConfirm(); result.current.replacePrompt.onClose(); });
        expect(result.current.parentId).toBe('o');
    });

    it('chains into a sibling or a child, and finishes at the parent', () => {
        const { result, showGoalDetails } = host();
        act(() => result.current.start(parent));
        const { formKey } = result.current;
        act(() => result.current.formProps.onCreateComplete('sibling', { id: 'n' }, 'ShortTermGoal'));
        expect(result.current.formProps.initialChildType).toBe('ShortTermGoal');
        expect(result.current.formKey).toBe(formKey + 1);
        const child = { id: 'n', type: 'ShortTermGoal' };
        act(() => result.current.formProps.onCreateComplete('child', child, 'ShortTermGoal'));
        expect(result.current.parentId).toBe('n');
        act(() => result.current.formProps.onCreateComplete('done', { id: 'm' }, 'ImmediateGoal'));
        expect(showGoalDetails).toHaveBeenCalledWith(child);
        expect(result.current.isOpen).toBe(false);
    });

    it('refuses a level that cannot have children', () => {
        const { result, onNotAllowed } = host();
        act(() => result.current.start({ id: 'i', type: 'ImmediateGoal' }));
        expect(onNotAllowed).toHaveBeenCalled();
        expect(result.current.isOpen).toBe(false);
    });
});
