import React from 'react';

import Button from '../atoms/Button';
import ProgramName from '../atoms/ProgramName';
import ProgramDayStatusMark from '../programs/ProgramDayStatusMark';
import styles from '../../pages/CreateSession.module.css';

/** Where a new session stands: the chosen program day (today's or a previous one), or the active program, plus today's status mark. */
export default function CreateSessionSubtitle({
    selectedProgramDay,
    programContext,
    todayProgramView = null,
    primaryTodayProgramDay = null,
    onJumpToProgramDay = null,
}) {
    const programName = (source) => <ProgramName name={source.program_name} color={source.program_color} />;
    const blockName = (name, color) => (
        <strong
            className={styles.selectedBlockName}
            style={{ color: color || 'var(--color-brand-primary)' }}
        >{name}</strong>
    );
    const isViewingTodayProgramDay = Boolean(
        selectedProgramDay
        && primaryTodayProgramDay
        && !selectedProgramDay.is_previous
        && String(selectedProgramDay.day_id) === String(primaryTodayProgramDay.day_id)
    );

    let contextNode = null;
    if (selectedProgramDay?.is_previous) {
        contextNode = (
            <>
                {selectedProgramDay.day_name}
                {selectedProgramDay.block_name ? (
                    <> · {blockName(selectedProgramDay.block_name, selectedProgramDay.block_color)}</>
                ) : null}
                {' '}· {programName(selectedProgramDay)}
            </>
        );
    } else if (selectedProgramDay) {
        const dayLabel = selectedProgramDay.day_number
            ? `Day ${selectedProgramDay.day_number}`
            : selectedProgramDay.day_name;
        contextNode = (
            <>
                {dayLabel}
                {selectedProgramDay.block_name ? (
                    <> of {blockName(selectedProgramDay.block_name, selectedProgramDay.block_color)}</>
                ) : null}
                {' '}· {programName(selectedProgramDay)}
            </>
        );
    } else if (!programContext) {
        contextNode = 'Select a template or program day to begin your session.';
    } else {
        contextNode = (
            <>
                In {programContext.block_name ? (
                    <>{blockName(programContext.block_name, programContext.block_color || programContext.program_color)} · </>
                ) : null}{programName(programContext)}
            </>
        );
    }

    const showTodayStatus = Boolean(todayProgramView?.hasProgramDayToday && primaryTodayProgramDay);
    const targetCount = todayProgramView?.minTemplates || todayProgramView?.totalRequired || 0;
    const completedCount = todayProgramView?.completedCount || 0;
    const todayDayName = primaryTodayProgramDay?.day_name || 'Program day';

    let statusNode = null;
    if (showTodayStatus) {
        if (todayProgramView.isDayRest) {
            statusNode = (
                <span className={styles.todayStatus}>
                    <span>{todayDayName}</span>
                    <ProgramDayStatusMark status="rest" size="sm" decorative />
                    <span className={styles.todayStatusCount}>(Rest day)</span>
                </span>
            );
        } else if (todayProgramView.isDayComplete) {
            statusNode = (
                <span className={styles.todayStatus}>
                    <span>{todayDayName}</span>
                    <ProgramDayStatusMark status="complete" size="sm" decorative />
                    <span className={styles.todayStatusCount}>({completedCount}/{targetCount} complete)</span>
                </span>
            );
        } else {
            statusNode = (
                <span className={styles.todayStatus}>
                    <span>{todayDayName}</span>
                    <ProgramDayStatusMark status="scheduled" size="sm" decorative />
                    <span className={styles.todayStatusCount}>({completedCount}/{targetCount} complete)</span>
                    {!isViewingTodayProgramDay && onJumpToProgramDay ? (
                        <Button
                            unstyled
                            type="button"
                            className={styles.jumpTodayBtn}
                            onClick={onJumpToProgramDay}
                        >
                            Start today
                        </Button>
                    ) : null}
                </span>
            );
        }
    }

    return (
        <span className={styles.subtitleRow}>
            <span>{contextNode}</span>
            {statusNode}
        </span>
    );
}
