import React, { useId, useRef, useState } from 'react';

import Button from '../atoms/Button';
import DropdownMenu from '../atoms/DropdownMenu';
import { getProgramDayStatusSymbol } from '../../utils/programDayState';
import ProgramDayStatusMark from './ProgramDayStatusMark';
import styles from './ProgramSidePane.module.css';

export default function ProgramDayStatusMenu({
    name, date, today, state, manualStatus, occurrenceCount, pending, onSetStatus, periodName = null,
}) {
    const [open, setOpen] = useState(false);
    const menuId = useId();
    const triggerRef = useRef(null);
    const statusLabel = manualStatus ? `Manual ${manualStatus}`
        : periodName ? `Rest (${periodName})` : 'Automatic from completed sessions';
    const iconState = getProgramDayStatusSymbol({ state, manualStatus, closed: date < today });

    const chooseStatus = async (status) => {
        const succeeded = await onSetStatus?.(status);
        if (succeeded) {
            setOpen(false);
            triggerRef.current?.focus();
        }
    };

    return (
        <div className={styles.dayStatusMenuRoot}>
            <Button
                unstyled
                type="button"
                ref={triggerRef}
                className={styles.dayStatusTrigger}
                aria-label={`Change status for ${name} on ${date}: ${statusLabel}`}
                aria-expanded={open}
                aria-controls={menuId}
                onClick={() => setOpen((current) => !current)}
            ><ProgramDayStatusMark status={iconState} decorative /></Button>
            <DropdownMenu open={open} onClose={() => setOpen(false)} anchorRef={triggerRef} align="left" width={300}
                margin={12} unstyled id={menuId} className={styles.dayStatusDropdown} role="group" aria-label="Day status options">
                <strong>Day status</strong>
                <span role="status">{statusLabel}</span>
                {periodName && !manualStatus ? (
                    <p>An event protects this day. Choosing a status here overrides it for this date only.</p>
                ) : null}
                {occurrenceCount > 1 ? (
                    <p>This status applies to every scheduled definition on this date.</p>
                ) : null}
                <Button
                    unstyled
                    type="button"
                    disabled={pending || date > today}
                    aria-pressed={manualStatus === 'complete'}
                    title={date > today ? 'Future days cannot be marked complete' : undefined}
                    onClick={() => chooseStatus('complete')}
                ><ProgramDayStatusMark status="complete" decorative />Mark complete</Button>
                <Button
                    unstyled
                    type="button"
                    disabled={pending}
                    aria-pressed={manualStatus === 'rest'}
                    onClick={() => chooseStatus('rest')}
                ><ProgramDayStatusMark status="rest" decorative />Mark rest</Button>
                {manualStatus ? (
                    <Button unstyled type="button" disabled={pending} onClick={() => chooseStatus('automatic')}>
                        <ProgramDayStatusMark status="scheduled" decorative />Use automatic status
                    </Button>
                ) : null}
            </DropdownMenu>
        </div>
    );
}
