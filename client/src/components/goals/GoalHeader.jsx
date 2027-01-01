import React from 'react';
import SMARTIndicator from '../SMARTIndicator';
import { ChevronDownIcon } from '../atoms/AppIcons';
import Button from '../atoms/Button';
import CloseButton from '../atoms/CloseButton';
import GoalIcon from '../atoms/GoalIcon';
import { useTimezone } from '../../contexts/TimezoneContext';
import { formatDateInTimezone, formatLiteralDate } from '../../utils/dateUtils';
import { getAgeLabel } from '../../utils/goalTiming';
import useReadableColor from '../../hooks/useReadableColor';
import GoalHeaderTitle from './GoalHeaderTitle';
import styles from './GoalHeader.module.css';

function GoalHeader({
    mode,
    name,
    goal,
    goalType,
    goalColor,
    goalSecondaryColor,
    goalIcon = 'circle',
    goalIsSmart = false,
    onIconClick = null,
    isIconPickerOpen = false,
    parentGoal,
    parentGoalColor = null,
    parentGoalSecondaryColor = null,
    parentGoalIcon = null,
    parentGoalIsSmart = false,
    onClose, // Callback to close modal when navigating
    onCollapse, // Mobile panel collapse toggle
    deadline,
    isCompact = false, // Prop to control collapsed state
    goalStatus = 'active',
    isCompleted = false,
    completedAt = null,
    headerTabs = null,
    headerRef = null,
}) {
    const { timezone } = useTimezone();
    const createdAt = goal?.attributes?.created_at || goal?.created_at;
    const displayedDeadline = deadline || goal?.attributes?.deadline || goal?.deadline;
    const displayedCompletedAt = completedAt || goal?.attributes?.completed_at || goal?.completed_at;
    const ageLabel = getAgeLabel(createdAt);
    const createdDateLabel = createdAt
        ? formatDateInTimezone(createdAt, timezone, {
            month: 'short', day: 'numeric', year: 'numeric', hour: undefined, minute: undefined,
        })
        : null;
    const completedDateLabel = displayedCompletedAt
        ? formatDateInTimezone(displayedCompletedAt, timezone, {
            month: 'short',
            day: 'numeric',
            year: 'numeric',
            hour: 'numeric',
            minute: '2-digit',
        })
        : null;
    const dueDateLabel = (() => {
        const d = displayedDeadline;
        if (!d) return null;
        const rawDeadline = String(d);
        // Deadlines are often YYYY-MM-DD. Formatting those as UTC can shift the
        // displayed calendar date, so preserve their local date semantics.
        if (rawDeadline.length === 10 && !rawDeadline.includes('T')) {
            return formatLiteralDate(rawDeadline, {
                month: 'short',
                day: 'numeric',
                year: 'numeric',
            });
        }
        return formatDateInTimezone(d, timezone, {
            month: 'short',
            day: 'numeric',
            year: 'numeric',
        });
    })();
    const completionReplacesDue = isCompleted && completedDateLabel;
    const terminalDateLabel = completionReplacesDue ? completedDateLabel : dueDateLabel;
    const terminalDateTitle = completionReplacesDue ? 'Completed' : 'Due';
    const goalTextColor = useReadableColor(goalColor, 'text');
    const normalizedStatus = goalStatus === 'paused'
        ? 'paused'
        : goalStatus === 'inactive'
            ? 'inactive'
            : 'active';
    const statusConfig = {
        active: {
            label: 'Active',
            borderColor: 'color-mix(in srgb, var(--color-brand-success) 62%, var(--color-border))',
            background: 'color-mix(in srgb, var(--color-brand-success) 10%, transparent)',
            // Green on a green tint falls below 4.5:1; the border and tint carry the state.
            color: 'var(--color-text-primary)',
        },
        inactive: {
            label: 'Inactive',
            borderColor: 'var(--color-border)',
            background: 'color-mix(in srgb, var(--color-bg-card) 72%, transparent)',
            color: 'var(--color-text-secondary)',
        },
        paused: {
            label: 'Paused',
            borderColor: 'color-mix(in srgb, var(--color-brand-primary) 62%, var(--color-border))',
            background: 'color-mix(in srgb, var(--color-brand-primary) 14%, transparent)',
            color: 'var(--color-brand-primary)',
        },
    }[normalizedStatus];

    return (
        <div
            ref={headerRef}
            className={`${styles.header} ${headerTabs ? styles.headerWithTabs : ''}`}
            style={{
                '--goal-header-color': goalColor,
                '--goal-header-text': goalTextColor,
                '--goal-status-border': statusConfig.borderColor,
                '--goal-status-bg': statusConfig.background,
                '--goal-status-color': statusConfig.color,
            }}
        >
            {/* Top Row: Name and Close Button */}
            <div className={styles.topRow}>
                {onIconClick ? (
                    <Button
                        unstyled
                        type="button"
                        onClick={onIconClick}
                        title="Choose goal shape"
                        aria-label="Choose goal shape"
                        aria-pressed={isIconPickerOpen}
                        className={`${styles.titleIcon} ${styles.titleIconButton} ${isIconPickerOpen ? styles.titleIconButtonActive : ''}`}
                    >
                        <GoalIcon
                            shape={goalIcon}
                            color={goalColor}
                            secondaryColor={goalSecondaryColor || 'var(--color-bg-surface)'}
                            isSmart={goalIsSmart}
                            size={28}
                        />
                    </Button>
                ) : (
                    <span className={styles.titleIcon} aria-hidden="true">
                        <GoalIcon
                            shape={goalIcon}
                            color={goalColor}
                            secondaryColor={goalSecondaryColor || 'var(--color-bg-surface)'}
                            isSmart={goalIsSmart}
                            size={28}
                        />
                    </span>
                )}
                <GoalHeaderTitle name={mode === 'create' ? (name || 'New Goal') : (name || goal.name)} />
                <div className={styles.actions}>
                    {onCollapse && (
                        <Button
                            unstyled
                            type="button"
                            onClick={onCollapse}
                            title="Collapse panel"
                            aria-label="Collapse panel"
                            className={styles.collapseButton}
                        >
                            <ChevronDownIcon size={16} />
                        </Button>
                    )}
                    {onClose && (
                        <CloseButton
                            onClick={onClose}
                            size={20}
                            className={styles.closeButton}
                        />
                    )}
                </div>
            </div>


            {/* Collapsible Section: Badges, Status, Dates */}
            <div className={`${styles.metaPanel} ${isCompact ? styles.metaPanelCompact : ''}`}>
                {/* Second Row: Badges, Status, and Dates */}
                <div className={styles.metaRow}>
                    {/* Pans sideways on phones; focusable so keyboard users can scroll it too. */}
                    <div className={`${styles.badgeRow} ${styles.metadataRail}`} tabIndex={0} role="group" aria-label="Goal status and dates">
                        <span className={styles.smartBadgeTarget} data-onboarding-target="smart-badge">
                            <SMARTIndicator
                                goal={goal}
                                goalType={goalType}
                                color={goalColor}
                            />
                        </span>
                        {mode === 'create' && (
                            <span className={styles.createLabel}>
                                + Create
                            </span>
                        )}
                        {mode !== 'create' && (
                            <span className={styles.statusBadge}>
                                {statusConfig.label}
                            </span>
                        )}

                        {mode === 'create' && parentGoal && (
                            <span className={styles.parentLabel}>
                                <span>under</span>
                                {parentGoalIcon && (
                                    <span className={styles.parentGoalIcon} aria-hidden="true">
                                        <GoalIcon
                                            shape={parentGoalIcon}
                                            color={parentGoalColor || 'var(--color-text-secondary)'}
                                            secondaryColor={parentGoalSecondaryColor || 'var(--color-bg-surface)'}
                                            isSmart={parentGoalIsSmart}
                                            size={14}
                                        />
                                    </span>
                                )}
                                <strong className={styles.parentGoalName}>{parentGoal.attributes?.name || parentGoal.name}</strong>
                            </span>
                        )}

                        {(mode !== 'create' && (createdAt || terminalDateLabel)) && (
                            <div className={styles.dateRow}>
                                {createdAt && (
                                    <div className={styles.dateItem}>
                                        <span className={styles.dateLabel}>Created</span>
                                        <span className={styles.dateValue}>{createdDateLabel}</span>
                                    </div>
                                )}
                                {terminalDateLabel && (
                                    <div className={styles.dateItem}>
                                        <span className={styles.dateLabel}>{terminalDateTitle}</span>
                                        <span className={styles.dateValue}>{terminalDateLabel}</span>
                                    </div>
                                )}
                                {ageLabel && (
                                    <div className={styles.dateItem}>
                                        <span className={styles.dateLabel}>Age</span>
                                        <span className={styles.dateValue}>
                                            {ageLabel}
                                        </span>
                                    </div>
                                )}
                            </div>
                        )}
                    </div>
                </div>
            </div>

            {headerTabs}
        </div>
    );
}

export default GoalHeader;
