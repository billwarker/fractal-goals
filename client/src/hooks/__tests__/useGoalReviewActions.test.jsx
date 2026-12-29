import React from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, renderHook } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

import useGoalReviewActions from '../useGoalReviewActions';

const { calls, createNote } = vi.hoisted(() => ({ calls: [], createNote: vi.fn() }));
vi.mock('../../utils/api', () => ({ fractalApi: { updateGoal: async (_root, _goal, data) => { calls.push(['deadline', data]); } } }));
vi.mock('../../utils/api/fractalNotesApi', () => ({ fractalNotesApi: { createNote } }));
vi.mock('../../utils/notify', () => ({ default: { success: vi.fn(), error: vi.fn() } }));

describe('useGoalReviewActions', () => {
    const wrapper = ({ children }) => <QueryClientProvider client={new QueryClient()}>{children}</QueryClientProvider>;
    beforeEach(() => {
        calls.length = 0;
        createNote.mockReset().mockImplementation(async (_root, note) => { calls.push(['note', note.note_kind]); });
    });

    it('moves the deadline before writing the review, so retrying a failed one never repeats a note', async () => {
        createNote.mockRejectedValueOnce(new Error('offline'));
        const { result } = renderHook(() => useGoalReviewActions('r', 'g'), { wrapper });
        const write = () => act(() => result.current.writeReview({ schema: 1, status: 'at_risk' }, [], '2027-01-05'));

        expect(await write()).toBe(false);
        expect(await write()).toBe(true);
        expect(calls).toEqual([['deadline', { deadline: '2027-01-05' }], ['deadline', { deadline: '2027-01-05' }], ['note', 'goal_review']]);
    });

    it('leaves the deadline alone otherwise', async () => {
        const { result } = renderHook(() => useGoalReviewActions('r', 'g'), { wrapper });
        await act(() => result.current.writeReview({ schema: 1, status: 'on_track' }));
        expect(calls).toEqual([['note', 'goal_review']]);
    });
});
