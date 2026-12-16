/**
 * SessionSidePane - Persistent side panel for session detail view
 * 
 * Provides:
 * - Session info header (compact, expandable)
 * - Details: Session controls and goal hierarchy
 * - Progress: how an activity compares with its past sessions
 */

import React, { useId, useState } from 'react';
import { useTimezone } from '../../contexts/TimezoneContext';
import { formatDateValue } from '../../utils/dateUtils';
import SessionInfoPanel from './SessionInfoPanel';
import Button from '../atoms/Button';
import SessionCompletionButton from '../common/SessionCompletionButton';
import SidePaneHeader from '../common/SidePaneHeader';
import ViewToggleTabs from '../common/ViewToggleTabs';
import SessionGoalHierarchyPanel from './SessionGoalHierarchyPanel';
import SessionNotesPanel from './SessionNotesPanel';
import ProgressPanel from './ProgressPanel';
import styles from './SessionSidePane.module.css';

function SessionSidePane({
    model,
    showModeTabs = true,
    embedded = false
}) {
    const mode = model?.mode || 'details';
    const onModeChange = model?.onModeChange;
    const details = model?.details;
    const goals = model?.goals;
    const progress = model?.progress;
    const { timezone } = useTimezone();
    const pausedHintId = useId();
    const pausedAtLabel = details?.pausedAt
        ? formatDateValue(details.pausedAt, 'h:mm A', timezone)
        : null;
    const [detailsPanel, setDetailsPanel] = useState('hierarchy');

    return (
        <div className={`${styles.sessionSidepane} ${embedded ? styles.sessionSidepaneEmbedded : ''}`}>
            {/* Mode Toggle Header */}
            {showModeTabs && (
                <SidePaneHeader>
                    <ViewToggleTabs
                        items={[
                            { value: 'details', label: 'Details' },
                            { value: 'progress', label: 'Progress' },
                        ]}
                        value={mode}
                        onChange={onModeChange}
                        ariaLabel="Session side pane views"
                        style={{
                            '--view-toggle-panel-bg': 'var(--color-bg-sidebar)',
                        }}
                    />
                </SidePaneHeader>
            )}

            {/* Mode Content */}
            <div className={styles.sidepaneContent}>
                {mode === 'details' ? (
                    <div className={styles.detailsView}>
                        <div className={styles.detailsScroll}>
                            {/* Session Metadata Panel */}
                            <SessionInfoPanel />

                            {/* Session Controls */}
                            <div className={styles.sidebarActions}>
                                <SessionCompletionButton
                                    onClick={details?.onToggleComplete}
                                    completed={details?.isCompleted}
                                    title={pausedAtLabel
                                        ? `Ends the session at ${pausedAtLabel}, when it was paused. Resume first to keep timing.`
                                        : undefined}
                                    aria-describedby={pausedAtLabel ? pausedHintId : undefined}
                                    className={styles.sessionCompletionButton}
                                />
                                <Button
                                    onClick={details?.onOptions}
                                    variant="primary"
                                    title="Session Options"
                                    className={styles.optionsButton}
                                >
                                    Options
                                </Button>
                                {pausedAtLabel && (
                                    <p id={pausedHintId} className={styles.pausedCompletionHint}>
                                        Paused — completing now ends the session at {pausedAtLabel}.
                                    </p>
                                )}
                            </div>

                            {/* Divider */}
                            <div className={styles.divider}></div>

                            <div className={styles.detailsPanelToggle} aria-label="Details view">
                                <Button
                                    unstyled
                                    type="button"
                                    className={`${styles.detailsPanelButton} ${detailsPanel === 'hierarchy' ? styles.detailsPanelButtonActive : ''}`}
                                    onClick={() => setDetailsPanel('hierarchy')}
                                    aria-pressed={detailsPanel === 'hierarchy'}
                                >
                                    Goal Hierarchy
                                </Button>
                                <Button
                                    unstyled
                                    type="button"
                                    className={`${styles.detailsPanelButton} ${detailsPanel === 'notes' ? styles.detailsPanelButtonActive : ''}`}
                                    onClick={() => setDetailsPanel('notes')}
                                    aria-pressed={detailsPanel === 'notes'}
                                >
                                    Session Notes
                                </Button>
                            </div>
                        </div>

                        {detailsPanel === 'hierarchy' ? (
                            <SessionGoalHierarchyPanel
                                selectedActivity={goals?.selectedActivity}
                                onGoalClick={goals?.onGoalClick}
                                onGoalCreated={goals?.onGoalCreated}
                                readOnly={goals?.readOnly}
                                conditionSnapshots={goals?.conditionSnapshots}
                                activityGoalScope={goals?.activityGoalScope}
                                onGoalScopeToggle={goals?.onGoalScopeToggle}
                                className={styles.detailsGoalHierarchy}
                            />
                        ) : (
                            <SessionNotesPanel
                                rootId={details?.rootId}
                                sessionId={details?.sessionId}
                                onNoteAdded={details?.onNoteAdded}
                                notes={details?.notes}
                                previousSessionNotes={details?.previousSessionNotes}
                                addNote={details?.addNote}
                                updateNote={details?.updateNote}
                                deleteNote={details?.deleteNote}
                                carriedNotes={details?.carriedNotes}
                                setCarryForward={details?.setCarryForward}
                                className={styles.detailsSessionNotes}
                            />
                        )}
                    </div>
                ) : (
                    <ProgressPanel
                        rootId={progress?.rootId}
                        sessionId={progress?.sessionId}
                        selectedActivity={progress?.selectedActivity}
                        sessionActivityDefs={progress?.sessionActivityDefs}
                        sessionInstances={progress?.sessionInstances}
                    />
                )}
            </div>
        </div>
    );
}

export default SessionSidePane;
