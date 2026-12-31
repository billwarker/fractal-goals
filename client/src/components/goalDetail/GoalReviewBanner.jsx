import React from 'react';

import { describeCadence } from '../../utils/goalReview';
import Button from '../atoms/Button';
import styles from './GoalReviewBanner.module.css';

/**
 * "Review due" at the top of a goal's details, with a way to write the review. With `missedDeadline` (its due
 * text), "Deadline missed" instead: the review is where its next step is chosen.
 */
export default function GoalReviewBanner({ review, missedDeadline = null, onReview, isSaving = false }) {
    const title = missedDeadline ? 'Deadline missed' : 'Review due';
    return (
        <div className={styles.banner} role="region" aria-label={title}>
            <div className={styles.text}>
                <strong>{title}</strong>
                <span>
                    {missedDeadline
                        ? `${missedDeadline}. Review the goal and decide what’s next.`
                        : `Reviewed ${describeCadence(review?.cadence)}. Look back at the goal and what’s changed.`}
                </span>
            </div>
            <div className={styles.actions}>
                <Button size="sm" onClick={onReview} disabled={isSaving}>Review</Button>
            </div>
        </div>
    );
}
