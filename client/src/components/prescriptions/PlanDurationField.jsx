import { useState } from 'react';

import { compareDurations } from '../../utils/planComparison';
import { formatPlannedDuration, MAX_PLANNED_DURATION_SECONDS } from '../../utils/prescriptionModel';
import { DURATION_HINT, parseDurationExpression } from '../../utils/timeExpressions';
import Input from '../atoms/Input';
import comparisonStyles from './PlanComparison.module.css';
import styles from './PrescriptionEditor.module.css';

/**
 * How long an activity or circuit should take (or took, with `valueKind="logged"`), typed as the timer's
 * target is ("30m", "1h30m", "2:30"). Empty clears it. `compared` is the other column's prescription:
 * the change from it has no better or worse. Read-only shows nothing without a duration.
 */
export default function PlanDurationField({
    name,
    seconds,
    previousSeconds = null,
    onChange,
    idPrefix,
    valueKind = 'planned',
    disabled = false,
    readOnly = false,
    compared = null,
    alignKey,
}) {
    const [draft, setDraft] = useState(null);
    const [error, setError] = useState('');
    if (readOnly && !seconds) return null;
    const saved = formatPlannedDuration(seconds);
    const change = compared ? compareDurations(seconds, compared.duration_seconds) : null;
    const errorId = `${idPrefix}-duration-error`;

    const commit = () => {
        if (draft == null || readOnly) return;
        const parsed = draft.trim() ? parseDurationExpression(draft) : null;
        if (draft.trim() && (!parsed || parsed > MAX_PLANNED_DURATION_SECONDS)) {
            setError(parsed ? 'Use 24h or less' : DURATION_HINT);
            return;
        }
        setDraft(null);
        setError('');
        if ((parsed || null) !== (seconds || null)) onChange(parsed);
    };

    return (
        <div className={styles.durationField} data-align-key={alignKey}>
            <label className={styles.columnLabel} htmlFor={`${idPrefix}-duration`}>Duration</label>
            <Input
                unstyled
                id={`${idPrefix}-duration`}
                className={styles.valueInput}
                aria-label={`${name} ${valueKind} duration`}
                aria-invalid={Boolean(error)}
                aria-describedby={error ? errorId : undefined}
                value={draft ?? saved}
                placeholder={readOnly ? undefined : formatPlannedDuration(previousSeconds) || '30m'}
                autoComplete="off"
                disabled={disabled}
                readOnly={readOnly}
                onChange={(event) => { setDraft(event.target.value); setError(''); }}
                onBlur={commit}
                onKeyDown={(event) => { if (event.key === 'Enter') event.currentTarget.blur(); }}
            />
            {change ? <span className={`${comparisonStyles.delta} ${comparisonStyles.unchanged}`}>({change})</span> : null}
            {error ? <span id={errorId} role="alert" className={styles.durationError}>{error}</span> : null}
        </div>
    );
}
