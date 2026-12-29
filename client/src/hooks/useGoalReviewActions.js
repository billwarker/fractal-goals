import { useCallback, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';

import { fractalApi } from '../utils/api';
import { fractalNotesApi } from '../utils/api/fractalNotesApi';
import { refreshGoalReadModels } from '../utils/goalTreeCache';
import { formatError } from '../utils/mutationNotify';
import notify from '../utils/notify';
import { queryKeys } from './queryKeys';

/**
 * Goal review actions: write a guided review (a goal_review note with `review_data`, which restarts the cadence),
 * moving a missed deadline first when given one (saving a date twice is harmless; a retry never repeats a note), edit
 * one's answers (which keeps its date, so the cadence stands), or turn reviews back on. Each refreshes the goal trees,
 * whose `review` field carries the schedule.
 */
export default function useGoalReviewActions(rootId, goalId) {
    const queryClient = useQueryClient();
    const [isSaving, setIsSaving] = useState(false);

    const refresh = useCallback(() => Promise.all([
        refreshGoalReadModels(queryClient, queryKeys, rootId),
        queryClient.invalidateQueries({ queryKey: queryKeys.allNotesRoot(rootId) }),
        queryClient.invalidateQueries({ queryKey: queryKeys.goalNotesRoot(rootId) }),
    ]), [queryClient, rootId]);

    const run = useCallback(async (request, failure, success) => {
        setIsSaving(true);
        try {
            await request();
            await refresh();
            if (success) notify.success(success);
            return true;
        } catch (error) {
            notify.error(`${failure}: ${formatError(error)}`);
            // The request may have moved the deadline before it failed.
            void refresh();
            return false;
        } finally {
            setIsSaving(false);
        }
    }, [refresh]);

    return {
        isSaving,
        // The server derives the note's text from the answers.
        writeReview: (reviewData, attachments = [], deadline = null) => run(async () => {
            if (deadline) await fractalApi.updateGoal(rootId, goalId, { deadline });
            await fractalNotesApi.createNote(rootId, {
                review_data: reviewData, context_type: 'goal', context_id: goalId, goal_id: goalId, note_kind: 'goal_review',
                ...(attachments.length ? { attachments } : {}),
            });
        }, 'Couldn’t save the review', deadline ? 'Review saved and deadline moved' : 'Review saved'),
        editReview: (noteId, reviewData) => run(
            () => fractalNotesApi.updateNote(rootId, noteId, { review_data: reviewData }),
            'Couldn’t update the review',
            'Review updated',
        ),
        setReviewsOn: (on) => run(
            () => fractalApi.updateGoal(rootId, goalId, { review_disabled: !on }),
            'Couldn’t change reviews',
            on ? 'Reviews turned on' : 'Reviews turned off',
        ),
    };
}
