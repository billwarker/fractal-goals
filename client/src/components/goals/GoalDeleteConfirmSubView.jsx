import React, { useEffect, useRef, useState } from 'react';

import { useGoalDeletePreview } from '../../hooks/useGoalDeletePreview';
import { notesPhrase } from '../../utils/noteTypes';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import LoadingState from '../common/LoadingState';
import styles from '../GoalDetailModal.module.css';

const plural = (count, one, many) => (count === 1 ? one : many);

function impactList(preview) {
    const { activity_names: activities = [], activity_group_names: groups = [] } = preview;
    return [
        preview.descendant_count > 0
            && `${preview.descendant_count} ${plural(preview.descendant_count, 'goal', 'goals')} under it`,
        preview.note_count > 0 && notesPhrase(preview.note_count),
        activities.length > 0 && `Links to ${plural(activities.length, 'activity', 'activities')}: ${activities.join(', ')}`,
        groups.length > 0 && `Links to activity ${plural(groups.length, 'group', 'groups')}: ${groups.join(', ')}`,
        preview.has_activity_threshold && 'Its activity completion threshold',
        preview.sequence_position != null && `Its place in a sequence (step ${preview.sequence_position})`,
    ].filter(Boolean);
}

/**
 * Options → Delete, for every page that shows goal details: one confirmation listing what the server says
 * will go, typed when other goals go too, and — when the goal is a sequence's active step — whether its
 * next goal begins.
 */
export default function GoalDeleteConfirmSubView({
    rootId,
    goal,
    goalId,
    onConfirm,
    onDeletePreviewChange = null,
    registerFooterAction = null,
}) {
    const { data: preview, isError, isFetching, refetch } = useGoalDeletePreview(rootId, goalId);
    const [beginNext, setBeginNext] = useState(true);
    const [typed, setTyped] = useState('');
    const [isDeleting, setIsDeleting] = useState(false);
    const isDeletingRef = useRef(false);
    const isMountedRef = useRef(true);
    const name = goal?.name ?? goal?.attributes?.name ?? 'this goal';
    const needsTyping = (preview?.descendant_count ?? 0) > 0;
    const nextStep = preview?.next_step ?? null;
    const impactItems = preview ? impactList(preview) : [];
    const isDisabled = !preview || isDeleting || (needsTyping && typed.trim().toLowerCase() !== 'delete');
    const label = isDeleting ? 'Deleting…' : 'Delete Goal';

    const confirmRef = useRef(() => {});
    useEffect(() => {
        confirmRef.current = async () => {
            // The ref answers a second quick tap, before the disabled button has rendered.
            if (isDeletingRef.current) return;
            isDeletingRef.current = true;
            setIsDeleting(true);
            try {
                await onConfirm(nextStep ? { beginNext } : {});
            } finally {
                isDeletingRef.current = false;
                if (isMountedRef.current) setIsDeleting(false);
            }
        };
    });

    useEffect(() => {
        isMountedRef.current = true;
        return () => { isMountedRef.current = false; };
    }, []);

    useEffect(() => {
        onDeletePreviewChange?.(goalId);
        return () => onDeletePreviewChange?.(null);
    }, [goalId, onDeletePreviewChange]);

    useEffect(() => {
        registerFooterAction?.({
            label,
            variant: 'danger',
            disabled: isDisabled,
            onClick: () => confirmRef.current(),
        });
    }, [isDisabled, label, registerFooterAction]);

    useEffect(() => () => registerFooterAction?.(null), [registerFooterAction]);

    return (
        <div className={styles.optionsSubView}>
            <div className={styles.deleteConfirmCard}>
                <div className={styles.deleteConfirmHeader}>Delete goal?</div>
                <p className={styles.deleteConfirmSummary}>
                    “{name}” will be deleted. You can undo this right after.
                </p>
                {!preview && !isError ? <LoadingState label="Checking what this deletes…" /> : null}
                {!preview && isError ? (
                    <div className={styles.createErrorBanner} role="alert">
                        <p>Couldn’t check what this would delete.</p>
                        <Button size="sm" variant="secondary" onClick={() => refetch()} disabled={isFetching}>Try again</Button>
                    </div>
                ) : null}
                {impactItems.length > 0 ? (
                    <div className={styles.deleteImpactSection}>
                        <div className={styles.deleteImpactHeading}>What goes with it</div>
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
                            autoCapitalize="none"
                            autoComplete="off"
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
                    onClick={() => confirmRef.current()}
                >
                    <span className={styles.optionButtonTitle}>{label}</span>
                </Button>
            ) : null}
        </div>
    );
}
