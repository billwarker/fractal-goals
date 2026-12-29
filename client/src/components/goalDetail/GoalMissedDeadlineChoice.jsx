import React, { useId } from 'react';

import { deadlineWarnings, describeDeadlineWarning } from '../../utils/goalDeadlineRules';
import { formatDueDate } from '../../utils/goalDueFormat';
import Input from '../atoms/Input';
import styles from './GoalMissedDeadlineChoice.module.css';

/**
 * What a review of a missed deadline decides: keep the deadline, move it (with the usual soft warnings), or break
 * the goal into child goals where it can have them.
 * @param {{ choice: 'keep' | 'move' | 'children', deadline: string }} value
 */
export default function GoalMissedDeadlineChoice({ value, onChange, today, deadlineContext, canAddChild = false }) {
    const id = useId();
    const warnings = value.choice === 'move' ? deadlineWarnings(value.deadline, deadlineContext) : [];
    const past = value.choice === 'move' && Boolean(value.deadline) && value.deadline < today;
    const options = [
        { key: 'keep', label: 'Keep the deadline' },
        { key: 'move', label: 'Move the deadline' },
        ...(canAddChild ? [{ key: 'children', label: 'Break into child goals', note: 'Add the first one after saving this review.' }] : []),
    ];
    const dateField = (
        <div className={styles.date}>
            <Input
                type="date"
                aria-label="New deadline"
                min={today}
                value={value.deadline}
                onChange={(event) => onChange({ ...value, deadline: event.target.value })}
                aria-describedby={!past && warnings.length ? `${id}-warnings` : undefined}
            />
            {past ? <p className={styles.past} role="alert">Choose today or a later date.</p> : null}
            {!past && warnings.length ? (
                <ul className={styles.warnings} id={`${id}-warnings`}>
                    {warnings.map((warning) => (
                        <li key={warning.code}>{describeDeadlineWarning(warning, (iso) => formatDueDate(iso, value.deadline))}</li>
                    ))}
                </ul>
            ) : null}
        </div>
    );
    return (
        <fieldset className={styles.choice}>
            <legend className={styles.legend}>What’s next for this goal?</legend>
            {options.map((option) => (
                <React.Fragment key={option.key}>
                    <label className={styles.option}>
                        <Input
                            unstyled
                            type="radio"
                            id={`${id}-${option.key}`}
                            name={id}
                            checked={value.choice === option.key}
                            onChange={() => onChange({ ...value, choice: option.key })}
                        />
                        <span>{option.label}{option.note ? <small>{option.note}</small> : null}</span>
                    </label>
                    {option.key === 'move' && value.choice === 'move' ? dateField : null}
                </React.Fragment>
            ))}
        </fieldset>
    );
}
