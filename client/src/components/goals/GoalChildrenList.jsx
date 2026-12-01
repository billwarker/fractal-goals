import React from 'react';
import { findGoalById, getTypeDisplayName } from '../../utils/goalHelpers';
import { isSMART } from '../../utils/smartHelpers';
import { useGoalLevels } from '../../contexts/GoalLevelsContext';;
import GoalIcon from '../atoms/GoalIcon';
import styles from './GoalChildrenList.module.css';

/**
 * Format a date as "Feb 10th, 2026"
 */
function formatCompletedDate(dateStr) {
    if (!dateStr) return null;
    const date = new Date(dateStr);
    if (isNaN(date)) return null;

    const month = date.toLocaleString('en-US', { month: 'short' });
    const day = date.getDate();
    const year = date.getFullYear();

    // Ordinal suffix
    const suffix = (d) => {
        if (d >= 11 && d <= 13) return 'th';
        switch (d % 10) {
            case 1: return 'st';
            case 2: return 'nd';
            case 3: return 'rd';
            default: return 'th';
        }
    };

    return `${month} ${day}${suffix(day)}, ${year}`;
}

function GoalChildrenList({
    treeData,
    goalId,
    childType,
    onGoalSelect
}) {
    const { getGoalColor, getGoalSecondaryColor, getGoalIcon } = useGoalLevels();
    const node = findGoalById(treeData, goalId);
    const children = node?.children || [];

    if (children.length === 0) return null;

    const completedColor = getGoalColor('Completed');
    const completedSecondaryColor = getGoalSecondaryColor('Completed');

    return (
        <div className={styles.inlineBlock4}>
            <label className={styles.inlineBlock1}>
                Associated {getTypeDisplayName(childType)}s
            </label>
            <div className={styles.inlineBlock2}>
                {children.map(child => {
                    const childId = child.attributes?.id || child.id;
                    const childCompleted = child.attributes?.completed || child.completed;
                    const childCompletedAt = child.attributes?.completed_at || child.completed_at;
                    const childIsSmart = isSMART(child);

                    // Use completion colors if completed, otherwise goal-level colors
                    const iconColor = childCompleted ? completedColor : getGoalColor(childType);
                    const iconSecondaryColor = childCompleted ? completedSecondaryColor : getGoalSecondaryColor(childType);
                    const textColor = childCompleted ? completedColor : getGoalColor(childType);

                    return (
                        <div
                            key={childId}
                            onClick={() => onGoalSelect && onGoalSelect(child)}
                            className={`${styles.childRow} ${childCompleted ? styles.childRowCompleted : ''}`}
                        >
                            <div className={styles.inlineBlock3}>
                                <GoalIcon
                                    shape={getGoalIcon(childType)}
                                    color={iconColor}
                                    secondaryColor={iconSecondaryColor}
                                    isSmart={childIsSmart}
                                    size={30}
                                />
                                <span style={{ fontSize: '13px', fontWeight: 'bold', color: textColor }}>
                                    {child.name}
                                </span>
                            </div>
                            {childCompleted && (
                                <span style={{ color: completedColor, fontSize: '11px', fontWeight: 'bold', whiteSpace: 'nowrap' }}>
                                    ✓ {childCompletedAt ? `Completed on ${formatCompletedDate(childCompletedAt)}` : 'Done'}
                                </span>
                            )}
                        </div>
                    );
                })}
            </div>
        </div>
    );
}

export default GoalChildrenList;
