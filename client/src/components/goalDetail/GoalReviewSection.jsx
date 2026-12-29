import React from 'react';

import { useTimezone } from '../../contexts/TimezoneContext';
import useGoalReviewActions from '../../hooks/useGoalReviewActions';
import { getISOYMDInTimezone } from '../../utils/dateUtils';
import { describeMissedDeadline, getGoalReview, isReviewDue } from '../../utils/goalReview';
import Button from '../atoms/Button';
import GoalReviewBanner from './GoalReviewBanner';
import GoalReviewForm from './GoalReviewForm';
import styles from './GoalReviewBanner.module.css';

/**
 * The top of a goal's details: "Deadline missed" on any level, "Review due" on review levels, or a way back on
 * when reviews are off. A missed deadline comes first: its one review settles both. Renders nothing otherwise.
 */
export function GoalReviewPrompt({ rootId, goal, goalId, onReview }) {
    const { timezone } = useTimezone();
    const today = getISOYMDInTimezone(new Date(), timezone || 'UTC');
    const review = getGoalReview(goal);
    const { isSaving, setReviewsOn } = useGoalReviewActions(rootId, goalId);
    const missedDeadline = describeMissedDeadline(goal, timezone);
    if (missedDeadline) {
        return <GoalReviewBanner missedDeadline={missedDeadline} isSaving={isSaving} onReview={onReview} />;
    }
    if (review?.status === 'off') {
        return (
            <div className={styles.offRow}>
                <span>Reviews are off for this goal.</span>
                <Button unstyled className={styles.inlineAction} disabled={isSaving} onClick={() => setReviewsOn(true)}>
                    Turn on
                </Button>
            </div>
        );
    }
    if (!isReviewDue(review, today)) return null;
    return (
        <GoalReviewBanner review={review} isSaving={isSaving} onReview={onReview} />
    );
}

/**
 * Writing a review, or editing `editingNote`'s answers; calls `onDone` once saved, with what a review of a missed
 * deadline decided: `{ deadline }` moved to, or `{ addChild: true }`.
 */
export function GoalReviewComposer({
    rootId, goal, goalId, onDone, onCancel = onDone, registerFooterAction, editingNote = null, deadlineContext, canAddChild = false,
}) {
    const { isSaving, writeReview, editReview } = useGoalReviewActions(rootId, goalId);
    return (
        <GoalReviewForm
            rootId={rootId}
            goal={goal}
            goalId={goalId}
            isSaving={isSaving}
            onCancel={onCancel}
            registerFooterAction={registerFooterAction}
            editingNote={editingNote}
            deadlineContext={deadlineContext}
            canAddChild={canAddChild}
            onSubmit={async (reviewData, attachments, outcome = {}) => {
                const saved = editingNote
                    ? await editReview(editingNote.id, reviewData)
                    : await writeReview(reviewData, attachments, outcome.deadline);
                if (saved) onDone(outcome);
                return saved;
            }}
        />
    );
}
