import React, { useEffect, useRef, useState } from 'react';

import { useGoalSequence } from '../../hooks/useGoalSequenceQueries';
import { useOwnedNoteCount } from '../../hooks/useOwnedNoteCount';
import { getGoalCompletionCondition } from '../../utils/goalConditions';
import { notesPhrase } from '../../utils/noteTypes';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import styles from '../GoalDetailModal.module.css';

/**
 * Options → Delete, for every page that shows goal details: one confirmation, typed when the
 * goal has children, and — when the goal is a sequence's active step — whether its next goal
 * begins.
 */
export default function GoalDeleteConfirmSubView({
    rootId,
    goal,
    goalId,
    childCount = 0,
    associatedActivities = [],
    associatedActivityGroups = [],
    onConfirm,
    registerFooterAction = null,
}) {
    const read = (key) => goal?.[key] ?? goal?.attributes?.[key];
    const inSequence = Boolean(read('sequence_track_id'));
    const sequencePosition = read('sequence_position');
    const isActiveStep = inSequence && !read('completed') && !read('paused');
    const sequenceQuery = useGoalSequence(rootId, goalId, { enabled: isActiveStep });
    const nextStep = isActiveStep ? sequenceQuery.data?.next_step : null;
    const [beginNext, setBeginNext] = useState(true);
    const [typed, setTyped] = useState('');
    const needsTyping = childCount > 0;
    const name = goal?.name ?? goal?.attributes?.name ?? 'this goal';
    // Its notes, reviews and completion notes (and those of the goals under it) go too.
    const noteCount = useOwnedNoteCount(rootId, { goal_id: goalId });
    const withNotes = noteCount ? ` Its ${notesPhrase(noteCount)} will be deleted too.` : '';
    const isDisabled = (needsTyping && typed !== 'delete') || (isActiveStep && sequenceQuery.isLoading);

    const directActivities = (associatedActivities || []).filter(
        (activity) => activity && activity.has_direct_association !== false && !activity.from_linked_group
    );
    const linkedGroups = associatedActivityGroups || [];
    const hasActivityThreshold = getGoalCompletionCondition(goal) === 'activity_threshold';

    const impactItems = [];
    if (childCount > 0) {
        impactItems.push(`${childCount} child ${childCount === 1 ? 'goal' : 'goals'} (and their descendants)`);
    }
    if (directActivities.length > 0) {
        const names = directActivities.map((a) => a.name).join(', ');
        impactItems.push(`Activity ${directActivities.length === 1 ? 'association' : 'associations'}: ${names}`);
    }
    if (linkedGroups.length > 0) {
        const names = linkedGroups.map((g) => g.name).join(', ');
        impactItems.push(`Linked activity ${linkedGroups.length === 1 ? 'group' : 'groups'}: ${names}`);
    }
    if (hasActivityThreshold) {
        impactItems.push('Its activity completion threshold');
    }
    if (inSequence) {
        impactItems.push(`Its position in the sibling sequence${sequencePosition != null ? ` (Step ${sequencePosition})` : ''}`);
    }
    if (noteCount > 0) {
        impactItems.push(`Its ${notesPhrase(noteCount)}`);
    }

    const confirmRef = useRef(() => {});
    useEffect(() => {
        confirmRef.current = () => onConfirm(nextStep ? { beginNext } : {});
    });

    useEffect(() => {
        if (!registerFooterAction) return undefined;
        registerFooterAction({
            label: 'Delete Goal',
            variant: 'danger',
            disabled: isDisabled,
            onClick: () => confirmRef.current(),
        });
        return undefined;
    }, [isDisabled, registerFooterAction]);

    useEffect(() => () => registerFooterAction?.(null), [registerFooterAction]);

    return (
        <div className={styles.optionsSubView}>
            <div className={styles.deleteConfirmCard}>
                <div className={styles.deleteConfirmHeader}>Delete goal?</div>
                <p className={styles.deleteConfirmSummary}>
                    {needsTyping
                        ? `“${name}” and its ${childCount} child ${childCount === 1 ? 'goal' : 'goals'} (and their descendants) will be deleted.${withNotes}`
                        : `“${name}” will be deleted.${withNotes}`}
                </p>
                {impactItems.length > 0 ? (
                    <div className={styles.deleteImpactSection}>
                        <div className={styles.deleteImpactHeading}>What will be removed</div>
                        <ul className={styles.deleteImpactList}>
                            {impactItems.map((item) => (
                                <li key={item}>{item}</li>
                            ))}
                        </ul>
                    </div>
                ) : null}
                {nextStep ? (
                    <label className={styles.sequenceCheckbox}>
                        <Input unstyled type="checkbox" checked={beginNext} onChange={(event) => setBeginNext(event.target.checked)} />
                        <span>Begin next goal in sequence: <strong>{nextStep.name}</strong></span>
                    </label>
                ) : null}
                {needsTyping ? (
                    <div className={styles.deleteConfirmField}>
                        <label className={styles.deleteConfirmLabel} htmlFor="delete-goal-confirm-input">
                            Type <strong>delete</strong> to confirm
                        </label>
                        <Input
                            id="delete-goal-confirm-input"
                            type="text"
                            value={typed}
                            onChange={(event) => setTyped(event.target.value)}
                            placeholder="delete"
                            aria-label="Type delete to confirm"
                        />
                    </div>
                ) : null}
            </div>
            {!registerFooterAction ? (
                <Button
                    unstyled
                    type="button"
                    className={`${styles.optionButton} ${styles.inlineBlock2}`}
                    disabled={isDisabled}
                    onClick={() => onConfirm(nextStep ? { beginNext } : {})}
                >
                    <span className={styles.optionButtonTitle}>Delete Goal</span>
                </Button>
            ) : null}
        </div>
    );
}
