import { useState } from 'react';
import { createPortal } from 'react-dom';
import useAnchoredMenuController from '../../hooks/useAnchoredMenuController';
import useIsMobile from '../../hooks/useIsMobile';
import { formatAggValue } from '../../utils/progressAggregations';
import { isMetricValueEmpty } from '../../utils/sessionActivityMetrics';
import Button from '../atoms/Button';
import Tooltip from '../atoms/Tooltip';
import MetricCascadeButton from '../common/MetricCascadeButton';
import { EditPencilIcon } from '../atoms/AppIcons';
import DropdownMenu, { DropdownMenuItem } from '../atoms/DropdownMenu';
import Linkify from '../atoms/Linkify';
import CloseIcon from '../atoms/CloseIcon';
import RemoveButton from '../atoms/RemoveButton';
import { DeletedBadge } from '../ui/DeletedEntityFallback';
import { carriedNotesForInstance } from '../../utils/carriedNotes';
import ActivityPlanNote from './ActivityPlanNote';
import NoteQuickAdd from './NoteQuickAdd';
import NoteTimeline from './NoteTimeline';
import SessionActivityTimer from './SessionActivityTimer';
import SessionActivityProgressSummary, { SummaryDelta } from './SessionActivityProgressSummary';
import ActivityTagEditor from './ActivityTagEditor';
import {
    SessionItemCard,
    SessionItemHeader,
    SessionItemHeaderLeft,
    SessionItemHeaderRight,
    SessionItemOrderRail,
} from './SessionItemCardPrimitives';
import styles from './SessionActivityItem.module.css';
import InstanceGoalIcons, { useInstanceLowestGoals } from './InstanceGoalIcons';

function SessionActivityItemView({
    rootId,
    goalAssociationControl = null,
    handleActivityCardClick,
    isSelected,
    isDragging,
    showReorderButtons,
    onReorder,
    canMoveUp,
    canMoveDown,
    sessionIndex,
    setSelectedSetIndex,
    onFocus,
    exercise,
    def,
    activityDefinition,
    onOpenActivityBuilder,
    groupLabel,
    averageDuration,
    quickMode,
    onUpdate,
    onDuplicate,
    onClearValues,
    onCopyPreviousValues,
    showCopyPreviousValuesOption = false,
    copyPreviousValuesDisabled = false,
    copyPreviousValuesLabel = 'Copy values from previous instance',
    sessionDay = '',
    localStartTime,
    setStartTimeDraft,
    timezone,
    localStopTime,
    setStopTimeDraft,
    targetDurationInput,
    setTargetDurationInput,
    setTargetDurationError,
    targetDurationError,
    countdownPreview,
    isCountingDown,
    countdownRemaining,
    displayedDuration,
    isRunning,
    autoCompletedRef,
    hasTargetDurationInput,
    parsedTargetDuration,
    onDelete,
    hasSets,
    selectedSetIndex,
    bestSetIndex,
    hasMetrics,
    hasSplits,
    renderMetricEditor,
    renderMetricProgress,
    activityPlanNote = null,
    getSetPlanNote = () => null,
    getSetMetricDisplayValue,
    hasSetMetricDraft,
    handleSetMetricDraftChange,
    commitSetMetricInput,
    getMetricValue,
    isNextSetEmpty,
    handleCascade,
    yieldBySetIndex,
    activeProgress,
    prevYieldBySetIndex,
    deltaDisplayMode,
    handleRemoveSet,
    handleAddSet,
    getSingleMetricDisplayValue,
    hasSingleMetricDraft,
    handleSingleMetricDraftChange,
    commitSingleMetricInput,
    activityNotes,
    onUpdateNote,
    onDeleteNote,
    notePins = null,
    handleAddNote,
}) {
    const lowestGoals = useInstanceLowestGoals(rootId, exercise?.session_id, exercise);
    // Notes pinned to this activity from earlier sessions lead its own notes.
    const timelineNotes = [...carriedNotesForInstance(notePins?.carried, exercise), ...(activityNotes || [])];
    const [isOptionsOpen, setIsOptionsOpen] = useState(false);
    const isMobile = useIsMobile();
    const hasInstanceOptions = Boolean(onDuplicate || showCopyPreviousValuesOption || onClearValues || onDelete);
    const { anchorRef: optionsRef, menuRef: optionsMenuRef } = useAnchoredMenuController({
        open: isOptionsOpen,
        setOpen: setIsOptionsOpen,
        maxWidth: 240,
        estimatedHeight: 190,
    });

    const handleOptionAction = (event, action) => {
        event.stopPropagation();
        setIsOptionsOpen(false);
        action?.();
    };

    // "Cascade" copies a set's value into the following empty sets; the last set has none to fill.
    const renderCascadeButtons = (set, setIdx) => {
        if (setIdx >= exercise.sets.length - 1) return null;
        const buttons = [];
        const addButton = (m, splitId = null) => {
            const val = getMetricValue(set.metrics, m.id, splitId);
            if (isMetricValueEmpty(val) || !isNextSetEmpty(setIdx, m.id, splitId)) return;
            buttons.push(
                <MetricCascadeButton
                    key={splitId ? `${splitId}-${m.id}` : m.id}
                    value={val}
                    unit={m.unit}
                    destinationLabel="sets"
                    onClick={() => handleCascade(m.id, val, splitId, setIdx)}
                />
            );
        };
        if (hasSplits) {
            def.split_definitions.forEach((split) => def.metric_definitions.forEach((m) => addButton(m, split.id)));
        } else {
            def.metric_definitions.forEach((m) => addButton(m));
        }
        return buttons.length ? <div className={styles.cascadeButtonsContainer}>{buttons}</div> : null;
    };

    const renderRemoveSet = (setIdx) => (
        <Button
            unstyled
            onClick={(event) => {
                event.stopPropagation();
                handleRemoveSet(setIdx);
                // Its number now belongs to the next set, which must not inherit the choice (or the ×).
                if (selectedSetIndex === setIdx) {
                    setSelectedSetIndex(null);
                    onFocus?.(exercise, null);
                }
            }}
            className={styles.removeSetButton}
            aria-label="Remove set"
        >
            <CloseIcon size={14} />
        </Button>
    );

    return (
        <SessionItemCard
            onClick={handleActivityCardClick}
            isSelected={isSelected}
            isDragging={isDragging}
        >
            <SessionItemHeader>
                <SessionItemHeaderLeft>
                    <SessionItemOrderRail
                        showReorderButtons={showReorderButtons}
                        onReorder={onReorder}
                        canMoveUp={canMoveUp}
                        canMoveDown={canMoveDown}
                        sessionIndex={sessionIndex}
                    />
                    <div
                        onClick={(e) => {
                            e.stopPropagation();
                            // Clicking on activity name/header clears set selection
                            setSelectedSetIndex(null);
                            if (onFocus) onFocus(exercise, null);
                        }}
                        className={styles.activityNameContainer}
                     data-tag-width-boundary>
                            <div className={styles.activityIdentityText}>
                                <div className={`${styles.activityName} ${styles.activityNameFlex}`}>
                                    {/* Chooses the activity (the container's click), from the keyboard and assistive technology too. */}
                                    <span
                                        className={styles.activityNameFlex}
                                        role="button"
                                        tabIndex={0}
                                        aria-pressed={isSelected}
                                        onKeyDown={(event) => {
                                            if (event.key !== 'Enter' && event.key !== ' ') return;
                                            event.preventDefault();
                                            event.currentTarget.click();
                                        }}
                                    >
                                        {def.name}
                                        {!activityDefinition && <DeletedBadge />}
                                    </span>
                                    {(isSelected || (exercise.tags || []).length > 0) && (
                                        <div className={styles.activityHeaderActions}>
                                            {isSelected && onOpenActivityBuilder && activityDefinition?.id && (
                                                <Tooltip label="Edit activity definition" portal>
                                                    <Button
                                                        unstyled
                                                        type="button"
                                                        className={styles.editDefinitionButton}
                                                        onClick={(event) => {
                                                            event.stopPropagation();
                                                            onOpenActivityBuilder(activityDefinition);
                                                        }}
                                                        aria-label={`Edit ${def.name}`}
                                                    >
                                                        <EditPencilIcon size={14} />
                                                    </Button>
                                                </Tooltip>
                                            )}
                                            {isSelected && hasInstanceOptions && (
                                                <div className={styles.instanceOptionsWrapper} ref={optionsRef}>
                                                    <Button
                                                        unstyled
                                                        type="button"
                                                        className={styles.editDefinitionButton}
                                                        onClick={(event) => {
                                                            event.stopPropagation();
                                                            setIsOptionsOpen((open) => !open);
                                                        }}
                                                        title="Activity options"
                                                        aria-label={`${def.name} options`}
                                                        aria-expanded={isOptionsOpen}
                                                        aria-haspopup="menu"
                                                    >
                                                        ···
                                                    </Button>
                                                    {isOptionsOpen && createPortal(
                                                        <DropdownMenu
                                                            ref={optionsMenuRef}
                                                            className={styles.instanceOptionsMenu}
                                                            aria-label={`${def.name} activity options`}
                                                        >
                                                            {onDuplicate && (
                                                                <DropdownMenuItem
                                                                    onClick={(event) => handleOptionAction(event, onDuplicate)}
                                                                >
                                                                    Duplicate instance
                                                                </DropdownMenuItem>
                                                            )}
                                                            {showCopyPreviousValuesOption && (
                                                                <DropdownMenuItem
                                                                    disabled={copyPreviousValuesDisabled}
                                                                    onClick={(event) => handleOptionAction(event, onCopyPreviousValues)}
                                                                >
                                                                    {copyPreviousValuesLabel}
                                                                </DropdownMenuItem>
                                                            )}
                                                            {onClearValues && (
                                                                <DropdownMenuItem
                                                                    onClick={(event) => handleOptionAction(event, onClearValues)}
                                                                >
                                                                    Clear logged values
                                                                </DropdownMenuItem>
                                                            )}
                                                            {onDelete && !quickMode && (
                                                                <DropdownMenuItem
                                                                    danger
                                                                    onClick={(event) => handleOptionAction(event, onDelete)}
                                                                >
                                                                    Delete from session
                                                                </DropdownMenuItem>
                                                            )}
                                                        </DropdownMenu>,
                                                        document.body,
                                                    )}
                                                </div>
                                            )}
                                            {goalAssociationControl}
                                            {(isSelected || (exercise.tags || []).length > 0) && !quickMode && activityDefinition?.id && (
                                                <ActivityTagEditor
                                                    className={styles.headerScopeControl}
                                                    rootId={rootId}
                                                    activityId={activityDefinition.id}
                                                    instanceId={exercise.id}
                                                    assignmentVersion={exercise.tag_assignment_version}
                                                    tags={exercise.tags || []}
                                                    editable={isSelected}
                                                    triggerFirst
                                                    maxTagRows={2}
                                                />
                                            )}
                                        </div>
                                    )}
                                </div>
                                {(groupLabel || lowestGoals.length > 0) && (
                                    <div className={styles.activityMetaLine}>
                                        {groupLabel && (
                                            <span className={styles.activityGroupLabel}>{groupLabel}</span>
                                        )}
                                        {lowestGoals.length > 0 && groupLabel && (
                                            <span className={styles.activityMetaSeparator}>•</span>
                                        )}
                                        <InstanceGoalIcons goals={lowestGoals} directGoalIds={exercise?.associated_goal_ids} />
                                    </div>
                                )}
                                {def.description && (
                                    <div className={styles.activityDescription} title={def.description}>
                                        <Linkify
                                            className={styles.activityDescriptionContent}
                                            linkClassName={styles.activityDescriptionLink}
                                        >
                                            {def.description}
                                        </Linkify>
                                    </div>
                                )}
                            </div>
                    </div>
                </SessionItemHeaderLeft>

                <SessionItemHeaderRight>
                    {!quickMode && (
                        <SessionActivityTimer
                            exercise={exercise}
                            isSelected={isSelected}
                            timezone={timezone}
                            onUpdate={onUpdate}
                            sessionDay={sessionDay}
                            averageDuration={averageDuration}
                            localStartTime={localStartTime}
                            setStartTimeDraft={setStartTimeDraft}
                            localStopTime={localStopTime}
                            setStopTimeDraft={setStopTimeDraft}
                            targetDurationInput={targetDurationInput}
                            setTargetDurationInput={setTargetDurationInput}
                            setTargetDurationError={setTargetDurationError}
                            targetDurationError={targetDurationError}
                            countdownPreview={countdownPreview}
                            isCountingDown={isCountingDown}
                            countdownRemaining={countdownRemaining}
                            displayedDuration={displayedDuration}
                            isRunning={isRunning}
                            autoCompletedRef={autoCompletedRef}
                            hasTargetDurationInput={hasTargetDurationInput}
                            parsedTargetDuration={parsedTargetDuration}
                        />
                    )}
                </SessionItemHeaderRight>

                {/* Delete Button */}
                {!quickMode && (
                    <RemoveButton
                        onClick={onDelete}
                        className={styles.deleteButton}
                        aria-label="Delete activity"
                    />
                )}
            </SessionItemHeader>

            {/* Content Area */}
            <div className={styles.contentArea}>
                <ActivityPlanNote planNote={activityPlanNote} />

                {/* SETS VIEW */}
                {hasSets ? (
                    <div>
                        <div className={styles.setsContainer}>
                            {exercise.sets?.map((set, setIdx) => (
                                <div
                                    key={set.id || set.instance_id || `set-${setIdx}`}
                                    onClick={(e) => {
                                        e.stopPropagation(); // Prevent card click from firing
                                        const newSetIndex = selectedSetIndex === setIdx ? null : setIdx;
                                        setSelectedSetIndex(newSetIndex);
                                        // Notify parent of set selection change
                                        if (onFocus) onFocus(exercise, newSetIndex);
                                    }}
                                    className={`${styles.setRow} ${selectedSetIndex === setIdx ? styles.setRowSelected : ''} ${bestSetIndex === setIdx ? styles.setRowBestSet : ''}`}
                                >
                                    {/* Chooses the set (the row's click), from the keyboard and assistive technology too. */}
                                    <div
                                        className={styles.setNumber}
                                        role="button"
                                        tabIndex={0}
                                        aria-label={`Set ${setIdx + 1}`}
                                        aria-pressed={selectedSetIndex === setIdx}
                                        onKeyDown={(event) => {
                                            if (event.key !== 'Enter' && event.key !== ' ') return;
                                            event.preventDefault();
                                            event.currentTarget.click();
                                        }}
                                    >
                                        #{setIdx + 1}
                                    </div>

                                    <div className={styles.setMetricsContent}>
                                        {hasMetrics && (
                                            hasSplits ? (
                                                // Render metrics grouped by split
                                                def.split_definitions.map(split => (
                                                    <div key={split.id} className={styles.splitContainer}>
                                                        <span className={styles.splitLabel}>{split.name}</span>
                                                        {def.metric_definitions.map(m => (
                                                            <div key={m.id} className={styles.metricInputContainer}>
                                                                <label className={styles.metricLabel}>{m.name}</label>
                                                                {renderMetricEditor({
                                                                    metricDef: m,
                                                                    value: getSetMetricDisplayValue(setIdx, set.metrics, m.id, split.id),
                                                                    isDraft: hasSetMetricDraft(setIdx, m.id, split.id),
                                                                    inputClassName: `${styles.metricInput} ${styles.metricInputSmall}`,
                                                                    metaClassName: styles.metricMeta,
                                                                    unitClassName: styles.metricUnit,
                                                                    onDraftChange: (value) => handleSetMetricDraftChange(setIdx, m.id, value, split.id),
                                                                    onCommit: (value) => commitSetMetricInput(setIdx, m, split.id, value),
                                                                    progress: renderMetricProgress(m.id, { setIndex: setIdx, splitId: split.id }),
                                                                })}
                                                            </div>
                                                        ))}
                                                    </div>
                                                ))
                                            ) : (
                                                // Render metrics without splits (original behavior)
                                                def.metric_definitions.map(m => (
                                                    <div key={m.id} className={styles.metricInputContainer}>
                                                        <label className={styles.metricLabelLarge}>{m.name}</label>
                                                        {renderMetricEditor({
                                                            metricDef: m,
                                                            value: getSetMetricDisplayValue(setIdx, set.metrics, m.id),
                                                            isDraft: hasSetMetricDraft(setIdx, m.id),
                                                            inputClassName: `${styles.metricInput} ${styles.metricInputLarge}`,
                                                            metaClassName: `${styles.metricMeta} ${styles.metricMetaLarge}`,
                                                            unitClassName: styles.metricUnitLarge,
                                                            onDraftChange: (value) => handleSetMetricDraftChange(setIdx, m.id, value),
                                                            onCommit: (value) => commitSetMetricInput(setIdx, m, null, value),
                                                            progress: renderMetricProgress(m.id, { setIndex: setIdx }),
                                                        })}
                                                    </div>
                                                ))
                                            )
                                        )}

                                        {getSetPlanNote(setIdx) && (
                                            <p className={styles.planNote}>{getSetPlanNote(setIdx)}</p>
                                        )}

                                    </div>

                                    {/* Cascade buttons sit after every field, so fields line up across sets. */}
                                    {renderCascadeButtons(set, setIdx)}

                                    {(yieldBySetIndex?.[setIdx] != null || (!quickMode && activityDefinition?.id && set.id)) && (
                                        <div className={styles.setTrailingControls}>
                                            {yieldBySetIndex?.[setIdx] != null && (
                                                <span className={styles.setYield}>
                                                    Yield: {formatAggValue(yieldBySetIndex[setIdx])}
                                                    {!activeProgress?.is_first_instance && prevYieldBySetIndex?.[setIdx] != null && (
                                                        <SummaryDelta
                                                            current={yieldBySetIndex[setIdx]}
                                                            previous={prevYieldBySetIndex[setIdx]}
                                                            higherIsBetter
                                                            styles={styles}
                                                            displayMode={deltaDisplayMode}
                                                        />
                                                    )}
                                                </span>
                                            )}

                                            {!quickMode && activityDefinition?.id && set.id ? (
                                                <div className={styles.setTagsSlot}>
                                                    <ActivityTagEditor
                                                        rootId={rootId}
                                                        activityId={activityDefinition.id}
                                                        setId={set.id}
                                                        assignmentVersion={set.tag_assignment_version}
                                                        tags={set.tags || []}
                                                        inheritedTags={set.inherited_tags ?? exercise.tags ?? []}
                                                        editable={isSelected && selectedSetIndex === setIdx}
                                                    />
                                                </div>
                                            ) : null}
                                        </div>
                                    )}

                                    {/* On a phone it sits in the chosen set's corner, so a scrolling thumb can't remove others. */}
                                    {(!isMobile || selectedSetIndex === setIdx) && renderRemoveSet(setIdx)}
                                </div>
                            ))}
                        </div>
                        <Button
                            variant="secondary"
                            size="sm"
                            onClick={handleAddSet}
                            className={styles.addSetButton}
                        >
                            + Add Set
                        </Button>
                        <SessionActivityProgressSummary
                            sets={exercise.sets}
                            metricDefs={def.metric_definitions}
                            activeProgress={activeProgress}
                            displayMode={deltaDisplayMode}
                        />
                    </div>
                ) : (
                    /* SINGLE VIEW (NO SETS) */
                    hasMetrics ? (
                        hasSplits ? (
                            // Render metrics grouped by split in a grid
                            <div className={styles.singleMetricsContainerColumn}>
                                {def.split_definitions.map(split => (
                                    <div key={split.id} className={styles.singleMetricGroup}>
                                        <div className={styles.singleMetricGroupTitle}>{split.name}</div>
                                        <div className={styles.singleMetricGroupContent}>
                                            {def.metric_definitions.map(m => (
                                                <div key={m.id} className={styles.metricInputContainer}>
                                                    <label className={styles.metricLabelLarge}>{m.name}</label>
                                                    {renderMetricEditor({
                                                        metricDef: m,
                                                        value: getSingleMetricDisplayValue(exercise.metrics, m.id, split.id),
                                                        isDraft: hasSingleMetricDraft(m.id, split.id),
                                                        inputClassName: `${styles.metricInput} ${styles.metricInputLarge}`,
                                                        metaClassName: `${styles.metricMeta} ${styles.metricMetaLarge}`,
                                                        unitClassName: styles.metricUnitLarge,
                                                        onDraftChange: (value) => handleSingleMetricDraftChange(m.id, value, split.id),
                                                        onCommit: (value) => commitSingleMetricInput(m, split.id, value),
                                                        progress: renderMetricProgress(m.id, { splitId: split.id }),
                                                    })}
                                                </div>
                                            ))}
                                        </div>
                                    </div>
                                ))}
                            </div>
                        ) : (
                            // Render metrics without splits (original behavior)
                            <div className={styles.singleMetricsContainer}>
                                {def.metric_definitions.map(m => (
                                    <div key={m.id} className={styles.metricInputContainer}>
                                        <label className={styles.metricLabelLarge}>{m.name}</label>
                                        {renderMetricEditor({
                                            metricDef: m,
                                            value: getSingleMetricDisplayValue(exercise.metrics, m.id),
                                            isDraft: hasSingleMetricDraft(m.id),
                                            inputClassName: `${styles.metricInput} ${styles.metricInputLarge}`,
                                            metaClassName: `${styles.metricMeta} ${styles.metricMetaLarge}`,
                                            unitClassName: styles.metricUnitLarge,
                                            onDraftChange: (value) => handleSingleMetricDraftChange(m.id, value),
                                            onCommit: (value) => commitSingleMetricInput(m, null, value),
                                            progress: renderMetricProgress(m.id),
                                        })}
                                    </div>
                                ))}
                            </div>
                        )
                    ) : quickMode && (
                        <div className={styles.noMetricsMessage}>
                            This activity is completed when you complete the quick session.
                        </div>
                    )
                )}

                {!hasSets && (
                    <SessionActivityProgressSummary
                        sets={[]}
                        metricDefs={def.metric_definitions}
                        activeProgress={activeProgress}
                        displayMode={deltaDisplayMode}
                    />
                )}

                {/* Quick Note Add */}
                {/* Notes Section - Timeline + Quick Add */}
                {!quickMode && (
                    <div className={styles.notesSection}>
                        {timelineNotes.length > 0 && (
                            <div className={styles.notesTimelineContainer}>
                                <NoteTimeline
                                    notes={timelineNotes}
                                    onUpdate={onUpdateNote}
                                    onDelete={onDeleteNote}
                                    onCarryForward={notePins?.setCarryForward}
                                    compact={false}
                                />
                            </div>
                        )}
                        <NoteQuickAdd
                            rootId={rootId}
                            onSubmit={handleAddNote}
                            placeholder={selectedSetIndex !== null
                                ? `Note for Set #${selectedSetIndex + 1}...`
                                : "Add a note..."
                            }
                        />
                    </div>
                )}
            </div>

        </SessionItemCard>
    );
}

export default SessionActivityItemView;
