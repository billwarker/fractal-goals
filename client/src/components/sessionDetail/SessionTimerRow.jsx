import Button from '../atoms/Button';
import { PlayIcon, ResetIcon } from '../atoms/AppIcons';
import CompletionCheckIcon from '../atoms/CompletionCheckIcon';
import CompletionCheckBadge from '../common/CompletionCheckBadge';
import styles from './SessionTimerRow.module.css';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "2026-12-21 19:12:06" as the row shows it; `day` ("Dec 21") only when it isn't `referenceDay`. */
export function timerRowTime(localTime, referenceDay = '') {
    const match = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}:\d{2})(:\d{2})?/.exec(localTime || '');
    if (!match) return { day: '', minutes: '--:--', seconds: '' };
    const differs = referenceDay && localTime.slice(0, 10) !== referenceDay;
    return {
        day: differs ? `${MONTHS[Number(match[2]) - 1] || ''} ${Number(match[3])}` : '',
        minutes: match[4],
        seconds: match[5] || '',
    };
}

/**
 * A phone's timer: start, stop, duration and their actions on one line, for activities and circuits.
 * `state` is 'idle' | 'running' | 'paused' | 'done'. A time is a button only when `editable` allows it;
 * the caller renders the panel it opens (`openTarget`), and any messages, as children.
 */
export default function SessionTimerRow({
    state,
    startTime = '',
    stopTime = '',
    referenceDay = '',
    duration = '',
    durationAlert = false,
    idleField = null,
    editable = {},
    openTarget = null,
    onToggleTime,
    onStart,
    onReset,
    onComplete,
    disabled = false,
    entityName = 'activity',
    completedTitle = 'Completed',
    children = null,
}) {
    const idle = state === 'idle';
    const done = state === 'done';
    const act = (handler) => (event) => {
        event.stopPropagation();
        handler?.(event);
    };

    const renderTime = (target, value) => {
        const { day, minutes, seconds } = timerRowTime(value, referenceDay || startTime.slice(0, 10));
        const text = (
            <>
                {day && <span className={styles.day}>{day}</span>}
                <span>{minutes}<span className={styles.seconds}>{seconds}</span></span>
            </>
        );
        if (!editable[target]) return <span className={styles.time} title={value}>{text}</span>;
        return (
            <Button
                unstyled
                type="button"
                className={styles.time}
                aria-expanded={openTarget === target}
                aria-label={`Edit ${target} time, ${value || 'not set'}`}
                onClick={(event) => onToggleTime(event, target)}
            >
                {text}
            </Button>
        );
    };

    return (
        <div className={styles.timer} data-session-timer-row={state}>
            <div className={styles.row}>
                {idle ? idleField : (
                    <div className={styles.field}>
                        {done && (
                            <span className={styles.status} role="status" title={completedTitle}>
                                <CompletionCheckBadge decorative />
                                <span className={styles.visuallyHidden}>Completed</span>
                            </span>
                        )}
                        {state === 'paused' ? <span className={styles.paused}>Paused</span> : (
                            <>
                                {renderTime('start', startTime)}
                                <span className={styles.arrow} aria-hidden="true">→</span>
                                {done && renderTime('stop', stopTime)}
                            </>
                        )}
                        <span
                            className={`${styles.duration} ${state === 'running' ? styles.durationRunning : ''} ${durationAlert ? styles.durationAlert : ''}`}
                            title="Duration"
                        >
                            {duration}
                        </span>
                    </div>
                )}
                {idle ? (
                    <Button unstyled type="button" className={`${styles.button} ${styles.start}`} title="Start timer" disabled={disabled} onClick={act(onStart)}>
                        <PlayIcon size={13} />
                        <span>Start</span>
                    </Button>
                ) : (
                    <Button unstyled type="button" className={styles.button} title="Reset timer" aria-label="Reset timer" disabled={disabled} onClick={act(onReset)}>
                        <ResetIcon size={18} />
                    </Button>
                )}
                {!done && (
                    <Button
                        unstyled
                        type="button"
                        className={`${styles.button} ${idle ? styles.instantComplete : styles.complete}`}
                        title={idle ? 'Instant complete (0s duration)' : `Complete ${entityName}`}
                        aria-label={`Complete ${entityName}`}
                        disabled={disabled}
                        onClick={act(onComplete)}
                    >
                        <CompletionCheckIcon checked className={styles.check} />
                        {!idle && <span className={styles.completeLabel}>Complete</span>}
                    </Button>
                )}
            </div>
            {children}
        </div>
    );
}
