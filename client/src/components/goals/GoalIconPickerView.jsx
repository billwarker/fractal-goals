import React, { useMemo, useState } from 'react';

import { useTheme } from '../../contexts/ThemeContext';
import goalIconCatalog from '../../utils/goalIconCatalog.json';
import AnimatedGoalIcon from '../atoms/AnimatedGoalIcon';
import Badge from '../atoms/Badge';
import Button from '../atoms/Button';
import GoalIcon from '../atoms/GoalIcon';
import styles from './GoalIconPickerView.module.css';

const normalizeShape = (shape) => {
    if (!shape) return 'circle';
    const lower = String(shape).toLowerCase();
    return lower === 'twelvepointstar' ? 'twelve-point-star' : lower;
};

/**
 * In-place goal shape picker shown inside GoalDetailModal during edit or create flows.
 * Displays all canonical goal shapes with live color/SMART preview and a reflective quote.
 */
export default function GoalIconPickerView({
    selectedIcon = null,
    levelDefaultIcon = 'circle',
    onSelectIcon,
    goalColor,
    goalSecondaryColor,
    goalIsSmart = false,
    isRootGoal = false,
}) {
    const { animatedIcons = false } = useTheme() || {};
    const IconComponent = goalIsSmart && animatedIcons ? AnimatedGoalIcon : GoalIcon;
    const normalizedDefault = normalizeShape(levelDefaultIcon);
    const activeShape = normalizeShape(selectedIcon || normalizedDefault);
    const [hoveredShape, setHoveredShape] = useState(null);

    const previewShape = hoveredShape || activeShape;
    const previewInfo = useMemo(
        () => goalIconCatalog.find((item) => item.value === previewShape) || goalIconCatalog[0],
        [previewShape],
    );
    const isUsingDefault = !selectedIcon || normalizeShape(selectedIcon) === normalizedDefault;

    return (
        <div
            className={styles.container}
            style={{ '--picker-accent': goalColor }} /* one-off: dynamic goal accent custom property */
        >
            <div className={styles.headerRow}>
                <div>
                    <h3 className={styles.heading}>Choose goal shape</h3>
                    <p className={styles.subheading}>
                        {isRootGoal
                            ? "Choose the shape for this fractal's root goal."
                            : "Override this goal's icon, or keep its level default."}
                    </p>
                </div>
                {!isRootGoal && !isUsingDefault && (
                    <Button
                        type="button"
                        variant="secondary"
                        size="sm"
                        onClick={() => onSelectIcon(null)}
                        className={styles.resetButton}
                    >
                        Reset to level default
                    </Button>
                )}
            </div>

            <div className={styles.previewCard} aria-live="polite">
                <div className={styles.previewIconFrame}>
                    <IconComponent
                        key={`preview-${previewInfo.value}-${goalIsSmart}-${animatedIcons}`}
                        shape={previewInfo.value}
                        color={goalColor}
                        secondaryColor={goalSecondaryColor || 'var(--color-bg-surface)'}
                        isSmart={goalIsSmart}
                        size={52}
                    />
                </div>
                <div className={styles.previewCopy}>
                    <div className={styles.previewTitleRow}>
                        <span className={styles.previewName}>{previewInfo.label}</span>
                        {!isRootGoal && previewInfo.value === normalizedDefault && (
                            <Badge variant="neutral" size="sm">Level default</Badge>
                        )}
                    </div>
                    <blockquote className={styles.quote}>
                        &ldquo;{previewInfo.quote}&rdquo;
                    </blockquote>
                </div>
            </div>

            <div
                className={styles.grid}
                role="radiogroup"
                aria-label="Goal icon shapes"
            >
                {goalIconCatalog.map((item) => {
                    const isSelected = activeShape === item.value;
                    const isDefault = item.value === normalizedDefault;
                    return (
                        <Button
                            unstyled
                            key={item.value}
                            type="button"
                            role="radio"
                            aria-checked={isSelected}
                            className={`${styles.tile} ${isSelected ? styles.tileSelected : ''}`}
                            onClick={() => onSelectIcon(!isRootGoal && isDefault ? null : item.value)}
                            onMouseEnter={() => setHoveredShape(item.value)}
                            onMouseLeave={() => setHoveredShape(null)}
                            onFocus={() => setHoveredShape(item.value)}
                            onBlur={() => setHoveredShape(null)}
                        >
                            {!isRootGoal && isDefault && (
                                <span
                                    className={styles.defaultDot}
                                    title="Level default"
                                    aria-hidden="true"
                                />
                            )}
                            <IconComponent
                                shape={item.value}
                                color={goalColor}
                                secondaryColor={goalSecondaryColor || 'var(--color-bg-surface)'}
                                isSmart={goalIsSmart}
                                size={36}
                            />
                            <span className={styles.tileLabel}>{item.label}</span>
                        </Button>
                    );
                })}
            </div>
        </div>
    );
}
