import React from 'react';

import Button from '../atoms/Button';
import ChevronIcon from '../atoms/ChevronIcon';
import CloseButton from '../atoms/CloseButton';
import styles from './ActivityPicker.module.css';


export default function ActivityPickerHeader({
    headerLeading,
    headerActions = null,
    displayTitle,
    subtitle,
    isCopyMode,
    copyModeDescription = 'select an existing activity definition to duplicate into a new one.',
    showBackButton,
    onBack,
    collapsible = false,
    isMinimized = false,
    onToggleMinimized,
    showCloseButton,
    onClose,
}) {
    return (
        <div className={styles.header}>
            {headerLeading}
            {(displayTitle || subtitle || isCopyMode) && (
                <div className={styles.titleBlock}>
                    {displayTitle && <h3 className={styles.title}>{displayTitle}</h3>}
                    {subtitle && <div className={styles.subtitle}>{subtitle}</div>}
                    {isCopyMode && (
                        <div className={styles.subtitle}>
                            Copy mode: {copyModeDescription}
                        </div>
                    )}
                </div>
            )}
            <div className={styles.headerActions}>
                {showBackButton && (
                    <Button type="button" size="sm" variant="secondary" onClick={onBack}>
                        ← Back
                    </Button>
                )}
                {collapsible && onToggleMinimized && (
                    <Button
                        unstyled
                        type="button"
                        className={styles.collapseButton}
                        aria-expanded={!isMinimized}
                        aria-label={isMinimized ? 'Expand activity selector' : 'Minimize activity selector'}
                        title={isMinimized ? 'Expand activity selector' : 'Minimize activity selector'}
                        onClick={onToggleMinimized}
                    >
                        <ChevronIcon size={16} direction={isMinimized ? 'down' : 'up'} />
                    </Button>
                )}
                {showCloseButton && onClose && (
                    <CloseButton onClick={onClose} aria-label="Close activity picker" />
                )}
            </div>
            {/* Its own row, so what it holds never pushes the chevron out of the corner. */}
            {headerActions && <div className={styles.headerFilters}>{headerActions}</div>}
        </div>
    );
}
