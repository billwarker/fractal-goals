import { useState } from 'react';

import useIsMobile from '../../hooks/useIsMobile';
import { formatForInput, localToISO, validateTimerRange } from '../../utils/dateUtils';
import { formatPlannedDuration } from '../../utils/prescriptionModel';
import { formatDuration } from '../../utils/sessionActivityMetrics';
import { PlayIcon, ResetIcon } from '../atoms/AppIcons';
import Button from '../atoms/Button';
import CompletionCheckIcon from '../atoms/CompletionCheckIcon';
import Input from '../atoms/Input';
import ActivityCompletionButton from '../common/ActivityCompletionButton';
import {
    SessionItemTimerActions,
    SessionItemTimerControls,
    SessionItemTimerMeta,
} from './SessionItemCardPrimitives';
import PlannedValueChip from './PlannedValueChip';
import SessionTimerRow from './SessionTimerRow';
import TimerConflictAction, { startTimerWithConflict } from './TimerConflictAction';
import useRelativeTimeAdjustment from './useRelativeTimeAdjustment';
import styles from './SessionActivityItem.module.css';
import rowStyles from './SessionTimerRow.module.css';

/** An activity's timer: SessionTimerRow on phones, separate start, stop and duration fields on wider screens. */
export default function SessionActivityTimer({
    exercise,
    isSelected,
    timezone,
    onUpdate,
    sessionDay,
    averageDuration,
    localStartTime,
    setStartTimeDraft,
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
}) {
    const isMobile = useIsMobile();
    const [timerConflictExtras, setTimerConflictExtras] = useState(null);
    const [timeInputErrors, setTimeInputErrors] = useState({ start: '', stop: '' });

    const getTimerRangeError = (target, isoValue) => {
        try {
            return validateTimerRange({
                target,
                candidateIso: isoValue,
                startIso: localStartTime ? localToISO(localStartTime, timezone) : null,
                stopIso: localStopTime ? localToISO(localStopTime, timezone) : null,
            });
        } catch {
            return '';
        }
    };

    const handleTimeDraftChange = (target, value) => {
        (target === 'start' ? setStartTimeDraft : setStopTimeDraft)(value);
        setTimeInputErrors((current) => ({ ...current, [target]: '' }));
    };

    const handleCommitTimeInput = async (event, target) => {
        const field = target === 'start' ? 'time_start' : 'time_stop';
        const setDraft = target === 'start' ? setStartTimeDraft : setStopTimeDraft;
        if (event.target.value) {
            let isoValue;
            try {
                isoValue = localToISO(event.target.value, timezone);
            } catch {
                setTimeInputErrors((current) => ({
                    ...current,
                    [target]: 'Use YYYY-MM-DD HH:MM:SS',
                }));
                return;
            }

            const rangeError = getTimerRangeError(target, isoValue);
            if (rangeError) {
                setTimeInputErrors((current) => ({ ...current, [target]: rangeError }));
                return;
            }

            try {
                const saved = await onUpdate(field, isoValue);
                if (saved?.error) throw saved.error;
                setDraft(null);
                setTimeInputErrors((current) => ({ ...current, [target]: '' }));
            } catch (error) {
                setTimeInputErrors((current) => ({
                    ...current,
                    [target]: error?.response?.data?.error
                        || error?.message
                        || 'Use YYYY-MM-DD HH:MM:SS',
                }));
            }
        } else {
            try {
                const saved = await onUpdate(field, null);
                if (saved?.error) throw saved.error;
                setDraft(null);
                setTimeInputErrors((current) => ({ ...current, [target]: '' }));
            } catch (error) {
                setTimeInputErrors((current) => ({
                    ...current,
                    [target]: error?.response?.data?.error || error?.message || 'Unable to save time',
                }));
            }
        }
    };

    const relativeTimeAdjustment = useRelativeTimeAdjustment({
        timezone,
        validate: getTimerRangeError,
        onApply: async (target, isoValue) => {
            const saved = await onUpdate(target === 'start' ? 'time_start' : 'time_stop', isoValue);
            if (!saved?.error) handleTimeDraftChange(target, null);
            return saved;
        },
    });

    const startTimer = (event) => startTimerWithConflict(event, {
        autoCompletedRef, hasTargetDurationInput, parsedTargetDuration, onUpdate,
        setError: setTargetDurationError, setConflict: setTimerConflictExtras,
    });
    const resetTimer = (event) => {
        event.stopPropagation();
        autoCompletedRef.current = false;
        setTargetDurationInput('');
        setTargetDurationError('');
        relativeTimeAdjustment.close();
        onUpdate('timer_action', 'reset');
    };
    const handleTargetDurationChange = (event) => {
        setTargetDurationInput(event.target.value);
        setTargetDurationError('');
    };
    const completedTitle = exercise.time_stop
        ? `Completed at ${formatForInput(exercise.time_stop, timezone)}`
        : 'Completed';
    const isDone = Boolean(exercise.time_stop || exercise.completed);
    const renderTimePanel = (target) => relativeTimeAdjustment.renderPanel(
        target,
        target === 'start' ? localStartTime : localStopTime,
        <Input
            unstyled
            type="text"
            className={`${styles.timeAdjustmentInput} ${rowStyles.exact} ${timeInputErrors[target] ? styles.timerInputError : ''}`}
            placeholder="YYYY-MM-DD HH:MM:SS"
            aria-label={`Activity ${target} time`}
            value={target === 'start' ? localStartTime : localStopTime}
            onChange={(event) => handleTimeDraftChange(target, event.target.value)}
            onBlur={(event) => { void handleCommitTimeInput(event, target); }}
            onKeyDown={(event) => { if (event.key === 'Enter') event.currentTarget.blur(); }}
        />,
    );
    // What the plan says it should take, else what it usually takes; with neither, an example of what to type.
    const planned = formatPlannedDuration(exercise.prescription?.duration_seconds);
    const durationHint = planned ? `Plan ${planned}` : averageDuration ? `Avg ${averageDuration.label}` : '';
    const planChip = planned && exercise.time_start ? <PlannedValueChip label={planned} /> : null;
    const completeLabel = <><CompletionCheckIcon checked size={12} /><span>Complete</span></>;
    const timeError = timeInputErrors.start || timeInputErrors.stop;

    return (
        <div className={styles.actionStack}>
            {isMobile ? (
                <SessionTimerRow
                    state={isDone ? 'done' : exercise.time_start ? 'running' : 'idle'}
                    startTime={formatForInput(exercise.time_start, timezone)}
                    stopTime={formatForInput(exercise.time_stop, timezone)}
                    referenceDay={sessionDay}
                    duration={formatDuration(isCountingDown ? countdownRemaining : displayedDuration)}
                    durationAlert={isCountingDown && countdownRemaining <= 10}
                    editable={{ start: true, stop: true }}
                    openTarget={relativeTimeAdjustment.activeTarget}
                    onToggleTime={relativeTimeAdjustment.toggle}
                    onStart={startTimer}
                    onReset={resetTimer}
                    onComplete={() => onUpdate('timer_action', 'complete')}
                    completedTitle={completedTitle}
                    idleField={(
                        <Input
                            unstyled
                            type="text"
                            placeholder={durationHint || 'Target 30m'}
                            aria-label="Target duration"
                            value={targetDurationInput}
                            onChange={handleTargetDurationChange}
                            onClick={(e) => e.stopPropagation()}
                            className={`${rowStyles.input} ${targetDurationError ? rowStyles.inputError : ''}`}
                        />
                    )}
                >
                    {!exercise.time_start && targetDurationError && (
                        <div className={rowStyles.error} role="alert">{targetDurationError}</div>
                    )}
                    {countdownPreview && <div className={rowStyles.hint}>{countdownPreview}</div>}
                    {planChip}
                    {timeError && <div className={rowStyles.error} role="alert">{timeError}</div>}
                    {renderTimePanel('start')}
                    {isDone && renderTimePanel('stop')}
                </SessionTimerRow>
            ) : (
                <SessionItemTimerControls>
                    <SessionItemTimerMeta>
                        {/* DateTime Start Field */}
                        <div className={styles.timerFieldContainer}>
                            <div className={styles.timerLabelRow}>
                                <label className={styles.timerLabel}>Start</label>
                                {isSelected && exercise.time_start && (
                                    relativeTimeAdjustment.renderToggle('start')
                                )}
                            </div>
                            <Input
                                unstyled
                                type="text"
                                placeholder="YYYY-MM-DD HH:MM:SS"
                                value={localStartTime}
                                aria-label="Activity start time"
                                title={localStartTime || 'YYYY-MM-DD HH:MM:SS'}
                                onChange={(e) => handleTimeDraftChange('start', e.target.value)}
                                onBlur={(e) => { void handleCommitTimeInput(e, 'start'); }}
                                className={`${styles.timerInput} ${timeInputErrors.start ? styles.timerInputError : ''}`}
                            />
                            {timeInputErrors.start && (
                                <div className={styles.timerValidationError}>{timeInputErrors.start}</div>
                            )}
                            {relativeTimeAdjustment.renderPanel('start', localStartTime)}
                        </div>

                        {/* DateTime Stop Field */}
                        <div className={styles.timerFieldContainer}>
                            <div className={styles.timerLabelRow}>
                                <label className={styles.timerLabel}>Stop</label>
                                {isSelected && exercise.time_stop && (
                                    relativeTimeAdjustment.renderToggle('stop')
                                )}
                            </div>
                            <Input
                                unstyled
                                type="text"
                                placeholder="YYYY-MM-DD HH:MM:SS"
                                value={localStopTime}
                                aria-label="Activity stop time"
                                title={localStopTime || 'YYYY-MM-DD HH:MM:SS'}
                                onChange={(e) => handleTimeDraftChange('stop', e.target.value)}
                                onBlur={(e) => { void handleCommitTimeInput(e, 'stop'); }}
                                disabled={!exercise.time_start}
                                className={`${styles.timerInput} ${!exercise.time_start ? styles.timerInputDisabled : ''} ${timeInputErrors.stop ? styles.timerInputError : ''}`}
                            />
                            {timeInputErrors.stop && (
                                <div className={styles.timerValidationError}>{timeInputErrors.stop}</div>
                            )}
                            {relativeTimeAdjustment.renderPanel('stop', localStopTime)}
                        </div>

                        {/* Duration Display / Pre-start target input */}
                        <div className={styles.timerFieldContainer}>
                            {!exercise.time_start ? (
                                <>
                                    <label className={styles.timerLabel}>Duration</label>
                                    <Input
                                        unstyled
                                        type="text"
                                        placeholder={durationHint || '30m'}
                                        aria-label="Target duration"
                                        value={targetDurationInput}
                                        onChange={handleTargetDurationChange}
                                        onClick={(e) => e.stopPropagation()}
                                        className={`${styles.timerInput} ${targetDurationError ? styles.timerInputError : ''}`}
                                        title="Optional: set a target duration to enable countdown mode"
                                    />
                                    {targetDurationError && (
                                        <div className={styles.timerValidationError}>{targetDurationError}</div>
                                    )}
                                    {countdownPreview && (
                                        <div className={styles.timerModeHint}>{countdownPreview}</div>
                                    )}
                                </>
                            ) : (
                                <>
                                    <label className={styles.timerLabel}>{isCountingDown ? 'Remaining' : 'Duration'} {planChip}</label>
                                    <div
                                        className={[
                                            styles.durationDisplay,
                                            isRunning ? styles.durationActive : styles.durationInactive,
                                            isCountingDown && countdownRemaining <= 10 ? styles.durationCountdownAlert : '',
                                        ].join(' ')}
                                    >{isCountingDown ? formatDuration(countdownRemaining) : formatDuration(displayedDuration)}</div>
                                </>
                            )}
                        </div>
                    </SessionItemTimerMeta>

                    <SessionItemTimerActions>
                        {!exercise.time_start ? (
                            <>
                                <Button
                                    unstyled
                                    onClick={startTimer}
                                    className={styles.startButton}
                                    title="Start timer"
                                >
                                    <PlayIcon size={13} />
                                    <span>Start</span>
                                </Button>
                                <ActivityCompletionButton
                                    onClick={(e) => {
                                        e.stopPropagation();
                                        onUpdate('timer_action', 'complete');
                                    }}
                                    className={styles.timerCompletionButton}
                                    size="sm"
                                    title="Instant complete (0s duration)"
                                    pendingLabel={completeLabel}
                                />
                            </>
                        ) : (!exercise.time_stop && !exercise.completed) ? (
                            <>
                                <Button
                                    unstyled
                                    onClick={resetTimer}
                                    className={styles.resetButton}
                                    title="Reset timer"
                                >
                                    <ResetIcon size={12} />
                                    <span>Reset</span>
                                </Button>
                                <ActivityCompletionButton
                                    onClick={(e) => {
                                        e.stopPropagation();
                                        onUpdate('timer_action', 'complete');
                                    }}
                                    className={styles.timerCompletionButton}
                                    size="sm"
                                    title="Complete activity"
                                    pendingLabel={completeLabel}
                                />
                            </>
                        ) : (
                            <>
                                <Button
                                    unstyled
                                    onClick={resetTimer}
                                    className={styles.resetButton}
                                    title="Reset timer"
                                >
                                    <ResetIcon size={12} />
                                    <span>Reset</span>
                                </Button>
                                <ActivityCompletionButton
                                    completed
                                    asStatus
                                    className={styles.timerCompletionButton}
                                    size="sm"
                                    title={completedTitle}
                                />
                            </>
                        )}
                    </SessionItemTimerActions>
                </SessionItemTimerControls>
            )}
            {!exercise.time_start && (
                <TimerConflictAction
                    conflict={timerConflictExtras}
                    onUpdate={onUpdate}
                    onResolved={() => setTimerConflictExtras(null)}
                />
            )}
        </div>
    );
}
