import { useTimezone } from '../../contexts/TimezoneContext';
import useIsMobile from '../../hooks/useIsMobile';
import useSecondTicker from '../../hooks/useSecondTicker';
import { formatForInput, validateTimerRange } from '../../utils/dateUtils';
import { formatPlannedDuration } from '../../utils/prescriptionModel';
import { formatClockDuration, liveCircuitSeconds } from '../../utils/sessionTime';
import { PlayIcon, ResetIcon } from '../atoms/AppIcons';
import Button from '../atoms/Button';
import CompletionCheckIcon from '../atoms/CompletionCheckIcon';
import Input from '../atoms/Input';
import CompletionButton from '../common/CompletionButton';
import {
    SessionItemTimerActions,
    SessionItemTimerControls,
    SessionItemTimerMeta,
} from '../sessionDetail/SessionItemCardPrimitives';
import PlannedValueChip from '../sessionDetail/PlannedValueChip';
import SessionTimerRow from '../sessionDetail/SessionTimerRow';
import rowStyles from '../sessionDetail/SessionTimerRow.module.css';
import useRelativeTimeAdjustment from '../sessionDetail/useRelativeTimeAdjustment';
import activityStyles from '../sessionDetail/SessionActivityItem.module.css';


export default function CircuitRunTimerControls({
    run,
    disabled,
    pending,
    isSelected,
    sessionDay = '',
    onAction,
}) {
    const { timezone } = useTimezone();
    // The shared clock keeps this in step with activity cards and the session's Activity total.
    const nowMs = useSecondTicker(run.status === 'active');

    const isMobile = useIsMobile();
    const planned = formatPlannedDuration(run.prescription?.duration_seconds);
    const planChip = planned && run.time_start ? <PlannedValueChip label={planned} /> : null;
    const actionsDisabled = disabled || pending;
    const canAdjust = !actionsDisabled && !run.is_paused && !run.total_paused_seconds;
    const localStartTime = formatForInput(run.time_start, timezone);
    const localStopTime = formatForInput(run.time_stop, timezone);
    const getTimerRangeError = (target, candidateIso) => validateTimerRange({
        target,
        candidateIso,
        startIso: run.time_start,
        stopIso: run.time_stop,
    });
    const relativeTimeAdjustment = useRelativeTimeAdjustment({
        timezone,
        validate: getTimerRangeError,
        onApply: (target, isoValue) => onAction({
            action: 'updateRunTiming',
            inlineError: true,
            value: { [target === 'start' ? 'time_start' : 'time_stop']: isoValue },
        }),
    });

    const invoke = (event, action) => {
        event.stopPropagation();
        onAction({ action });
    };

    if (isMobile) {
        const state = { planned: 'idle', active: 'running', paused: 'paused' }[run.status] || 'done';
        const editable = { start: canAdjust && Boolean(run.time_start), stop: canAdjust && Boolean(run.time_stop) };
        return (
            <SessionTimerRow
                state={state}
                startTime={localStartTime}
                stopTime={localStopTime}
                referenceDay={sessionDay}
                duration={formatClockDuration(liveCircuitSeconds(run, nowMs))}
                editable={editable}
                openTarget={relativeTimeAdjustment.activeTarget}
                onToggleTime={relativeTimeAdjustment.toggle}
                onStart={(event) => invoke(event, 'startRun')}
                onReset={(event) => invoke(event, 'resetRun')}
                onComplete={(event) => invoke(event, 'completeRun')}
                disabled={actionsDisabled}
                entityName="circuit"
                completedTitle={`Completed at ${localStopTime}`}
                idleField={<div className={`${rowStyles.field} ${rowStyles.idle}`}>{planned ? `Plan ${planned}` : 'Not started'}</div>}
            >
                {planChip}
                {editable.start && relativeTimeAdjustment.renderPanel('start', localStartTime)}
                {editable.stop && relativeTimeAdjustment.renderPanel('stop', localStopTime)}
            </SessionTimerRow>
        );
    }

    return (
        <SessionItemTimerControls>
            <SessionItemTimerMeta>
                <div className={activityStyles.timerFieldContainer}>
                    <div className={activityStyles.timerLabelRow}>
                        <label className={activityStyles.timerLabel} htmlFor={`circuit-${run.id}-start`}>Start</label>
                        {isSelected && canAdjust && run.time_start
                            && relativeTimeAdjustment.renderToggle('start')}
                    </div>
                    <Input
                        unstyled
                        id={`circuit-${run.id}-start`}
                        type="text"
                        className={activityStyles.timerInput}
                        placeholder="YYYY-MM-DD HH:MM:SS"
                        value={localStartTime}
                        readOnly
                        onClick={(event) => event.stopPropagation()}
                        title={`${localStartTime || 'No start time'} · Circuit timing is controlled by Start and Complete`}
                    />
                    {relativeTimeAdjustment.renderPanel('start', localStartTime)}
                </div>
                <div className={activityStyles.timerFieldContainer}>
                    <div className={activityStyles.timerLabelRow}>
                        <label className={activityStyles.timerLabel} htmlFor={`circuit-${run.id}-stop`}>Stop</label>
                        {isSelected && canAdjust && run.time_stop
                            && relativeTimeAdjustment.renderToggle('stop')}
                    </div>
                    <Input
                        unstyled
                        id={`circuit-${run.id}-stop`}
                        type="text"
                        className={`${activityStyles.timerInput} ${!run.time_start ? activityStyles.timerInputDisabled : ''}`}
                        placeholder="YYYY-MM-DD HH:MM:SS"
                        value={localStopTime}
                        readOnly
                        onClick={(event) => event.stopPropagation()}
                        title={`${localStopTime || 'No stop time'} · Circuit timing is controlled by Start and Complete`}
                    />
                    {relativeTimeAdjustment.renderPanel('stop', localStopTime)}
                </div>
                <div className={activityStyles.timerFieldContainer}>
                    <label className={activityStyles.timerLabel}>Duration {planChip}</label>
                    {!run.time_start ? (
                        <Input
                            unstyled
                            type="text"
                            className={activityStyles.timerInput}
                            aria-label="Circuit duration"
                            placeholder={planned ? `Plan ${planned}` : 'MM:SS'}
                            value=""
                            readOnly
                            onClick={(event) => event.stopPropagation()}
                            title="Circuit duration begins when the circuit starts"
                        />
                    ) : (
                        <div className={`${activityStyles.durationDisplay} ${run.status === 'active' ? activityStyles.durationActive : activityStyles.durationInactive}`}>
                            {formatClockDuration(liveCircuitSeconds(run, nowMs))}
                        </div>
                    )}
                </div>
            </SessionItemTimerMeta>
            <SessionItemTimerActions>
                {run.status === 'planned' && (
                    <Button
                        unstyled
                        type="button"
                        className={activityStyles.startButton}
                        onClick={(event) => invoke(event, 'startRun')}
                        disabled={actionsDisabled}
                        title="Start timer"
                    >
                        <PlayIcon size={13} /> <span>Start</span>
                    </Button>
                )}
                {run.status === 'paused' && (
                    <div className={activityStyles.completedBadge} title="Resume the session to continue this circuit">
                        Paused
                    </div>
                )}
                {run.status !== 'planned' && (
                    <Button
                        unstyled
                        type="button"
                        className={activityStyles.resetButton}
                        onClick={(event) => invoke(event, 'resetRun')}
                        disabled={actionsDisabled}
                        title="Reset timer"
                    >
                        <ResetIcon size={12} /> <span>Reset</span>
                    </Button>
                )}
                {run.status === 'completed' ? (
                    <CompletionButton
                        completed
                        asStatus
                        entityName="Circuit"
                        className={activityStyles.timerCompletionButton}
                        size="sm"
                        title={`Completed at ${localStopTime}`}
                    />
                ) : (
                    <CompletionButton
                        type="button"
                        entityName="Circuit"
                        aria-label="Complete circuit"
                        pendingLabel={<><CompletionCheckIcon checked size={12} /><span>Complete</span></>}
                        className={activityStyles.timerCompletionButton}
                        size="sm"
                        onClick={(event) => invoke(event, 'completeRun')}
                        disabled={actionsDisabled}
                        title={run.status === 'planned' ? 'Instant complete (0s duration)' : 'Complete circuit'}
                    />
                )}
            </SessionItemTimerActions>
        </SessionItemTimerControls>
    );
}
