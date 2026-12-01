/**
 * GoalNotesView — notes tab shown inside GoalDetailModal.
 *
 * Uses the shared NoteTimeline + NoteComposer.
 * Supports include_descendants toggle and include session/activity notes checkboxes.
 */

import React, { useState } from 'react';
import { NoteTimeline, NoteComposer } from '../notes';
import Button from '../atoms/Button';
import Input from '../atoms/Input';
import { useGoalNotes } from '../../hooks/useGoalNotes';
import LoadingState from '../common/LoadingState';
import styles from './GoalNotesView.module.css';

function GoalNotesView({ rootId, goalId, hideComposer = false, readOnlyNotes = null, onEditReview }) {
    const [includeDescendants, setIncludeDescendants] = useState(false);
    const [includeGoalNotes, setIncludeGoalNotes] = useState(true);
    const [includeActivityInstanceNotes, setIncludeActivityInstanceNotes] = useState(true);
    const [composing, setComposing] = useState(false);
    const isReadOnly = Array.isArray(readOnlyNotes);

    const {
        notes: fetchedNotes,
        isLoading: fetchedLoading,
        createNote,
        updateNote,
        deleteNote,
        setCarryForward,
    } = useGoalNotes(rootId, goalId, {
        includeDescendants,
        includeGoalNotes,
        includeActivityInstanceNotes,
    });

    const notes = isReadOnly ? readOnlyNotes : fetchedNotes;
    const isLoading = isReadOnly ? false : fetchedLoading;

    const handleCompose = async (content, linkedGoalId, activityDefinitionId, attachments = []) => {
        // Pre-linked to this goal; any linked goal from picker overrides
        const targetGoalId = linkedGoalId || goalId;
        await createNote({
            content,
            attachments,
            context_type: 'goal',
            context_id: targetGoalId,
            goal_id: targetGoalId,
            activity_definition_id: activityDefinitionId || undefined,
        });
        setComposing(false);
    };

    return (
        <div className={styles.container}>
            {/* Options row — hidden in read-only since descendants/composer can't fetch */}
            {!isReadOnly && (
            <div className={styles.optionsRow}>
                <div className={styles.filters} aria-label="Note filters">
                    <label className={`${styles.checkboxLabel} ${includeGoalNotes ? styles.checkboxLabelActive : ''}`}>
                        <Input
                            unstyled
                            type="checkbox"
                            checked={includeGoalNotes}
                            onChange={(e) => setIncludeGoalNotes(e.target.checked)}
                            className={styles.checkbox}
                        />
                        Goal Notes
                    </label>
                    <label className={`${styles.checkboxLabel} ${includeActivityInstanceNotes ? styles.checkboxLabelActive : ''}`}>
                        <Input
                            unstyled
                            type="checkbox"
                            checked={includeActivityInstanceNotes}
                            onChange={(e) => setIncludeActivityInstanceNotes(e.target.checked)}
                            className={styles.checkbox}
                        />
                        Activity Instance Notes
                    </label>
                    <label className={`${styles.checkboxLabel} ${includeDescendants ? styles.checkboxLabelActive : ''}`}>
                        <Input
                            unstyled
                            type="checkbox"
                            checked={includeDescendants}
                            onChange={(e) => setIncludeDescendants(e.target.checked)}
                            className={styles.checkbox}
                        />
                        Include Children Data
                    </label>
                </div>

                {!hideComposer && !composing && (
                    <Button
                        variant="primary"
                        size="sm"
                        className={styles.writeBtn}
                        onClick={() => setComposing(true)}
                        type="button"
                    >
                        + Write Note
                    </Button>
                )}
            </div>
            )}

            {/* Compose area */}
            {!isReadOnly && !hideComposer && composing && (
                <div className={styles.composeArea}>
                    <NoteComposer
                        rootId={rootId}
                        onSubmit={handleCompose}
                        onCancel={() => setComposing(false)}
                        prelinkedGoalId={goalId}
                    />
                </div>
            )}

            {/* Timeline */}
            <div className={styles.timelineArea}>
                {isLoading ? (
                    <LoadingState label="Loading notes…" />
                ) : (
                    <NoteTimeline
                        notes={notes}
                        onEdit={isReadOnly ? undefined : updateNote}
                        onEditReview={isReadOnly ? undefined : onEditReview}
                        onDelete={isReadOnly ? undefined : deleteNote}
                        onCarryForward={isReadOnly ? undefined : setCarryForward}
                        groupByDate={true}
                        showContext={includeDescendants}
                        showTypePill={false}
                        presentation="timeline"
                        emptyMessage="No notes on this goal yet."
                    />
                )}
            </div>
        </div>
    );
}

export default GoalNotesView;
