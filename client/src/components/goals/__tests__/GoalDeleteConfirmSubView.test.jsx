import React from 'react';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';

import GoalDeleteConfirmSubView from '../GoalDeleteConfirmSubView';

const { query } = vi.hoisted(() => ({ query: { current: null } }));
vi.mock('../../../hooks/useGoalDeletePreview', () => ({ useGoalDeletePreview: () => query.current }));

const preview = (fields = {}) => ({
    descendant_count: 0, note_count: 0, activity_names: [], activity_group_names: [],
    has_activity_threshold: false, sequence_position: null, next_step: null, ...fields,
});
const show = (data, props = {}) => {
    query.current = { data, isError: false, isFetching: false, refetch: vi.fn(), ...props.query };
    const onConfirm = props.onConfirm || vi.fn();
    render(<GoalDeleteConfirmSubView rootId="r" goal={{ name: 'Branch' }} goalId="g" onConfirm={onConfirm} />);
    return onConfirm;
};
const button = () => screen.getByRole('button', { name: /^Delet/ });
const typeDelete = (value = 'delete') => fireEvent.change(screen.getByLabelText('Type delete to confirm'), { target: { value } });

describe('GoalDeleteConfirmSubView', () => {
    it('needs "delete" typed even for a goal with nothing under it', async () => {
        const onConfirm = show(preview());
        expect(button()).toBeDisabled();
        typeDelete('delet');
        expect(button()).toBeDisabled();
        typeDelete();
        fireEvent.click(button());
        await waitFor(() => expect(onConfirm).toHaveBeenCalledWith({}));
    });

    it('lists the server\'s totals once each, and forgives the case and spaces of what is typed', async () => {
        const onConfirm = show(preview({
            descendant_count: 5, note_count: 3, activity_names: ['Scales'], activity_group_names: ['Warm-ups'], has_activity_threshold: true, sequence_position: 2,
        }));
        expect(screen.getAllByRole('listitem').map((item) => item.textContent)).toEqual([
            '5 goals under it', '3 notes', 'Links to activity: Scales', 'Links to activity group: Warm-ups',
            'Its activity completion threshold', 'Its place in a sequence (step 2)',
        ]);
        expect(button()).toBeDisabled();
        typeDelete('Delete ');
        fireEvent.click(button());
        await waitFor(() => expect(onConfirm).toHaveBeenCalledWith({}));
    });

    it('waits for the server to say what goes', () => {
        show(undefined);
        expect(button()).toBeDisabled();
        expect(screen.queryByText('What goes with it')).not.toBeInTheDocument();
    });

    it('offers another try when that check fails, and deletes nothing meanwhile', () => {
        const refetch = vi.fn();
        show(undefined, { query: { isError: true, refetch } });
        expect(button()).toBeDisabled();
        fireEvent.click(screen.getByRole('button', { name: 'Try again' }));
        expect(refetch).toHaveBeenCalled();
    });

    it("asks whether a sequence's next goal begins", async () => {
        const onConfirm = show(preview({ sequence_position: 1, next_step: { id: 'n', name: 'Next up' } }));
        const checkbox = screen.getByRole('checkbox', { name: /Begin next goal in sequence: Next up/ });
        expect(checkbox).toBeChecked();
        fireEvent.click(checkbox);
        typeDelete();
        fireEvent.click(button());
        await waitFor(() => expect(onConfirm).toHaveBeenCalledWith({ beginNext: false }));
    });

    it('deletes once however fast it is tapped, and can be tried again if refused', async () => {
        let finish;
        const onConfirm = show(preview(), { onConfirm: vi.fn(() => new Promise((resolve) => { finish = resolve; })) });
        typeDelete();
        fireEvent.click(button());
        fireEvent.click(button());
        expect(onConfirm).toHaveBeenCalledTimes(1);
        expect(button()).toHaveTextContent('Deleting…');
        await act(async () => finish());
        expect(button()).toBeEnabled();
    });
});
